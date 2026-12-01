part of 'vault_controller.dart';

/// Kết quả của [VaultReconnect.connectServer].
sealed class ConnectResult {
  const ConnectResult();
}

/// Đã nối. [passwordChanged]: từ giờ máy này mở kho bằng mật khẩu khác trước (mật khẩu đã đổi ở máy khác).
/// [recoveryChanged]: mã khôi phục trên máy này bị thay bằng bản của máy chủ.
/// [syncError]: đã nối nhưng lần đồng bộ đầu chưa xong, app sẽ thử lại.
final class ConnectDone extends ConnectResult {
  const ConnectDone({this.passwordChanged = false, this.recoveryChanged = false, this.syncError});
  final bool passwordChanged;
  final bool recoveryChanged;
  final String? syncError;
}

/// Không nối được. Kho và cài đặt trên máy giữ nguyên.
final class ConnectFailed extends ConnectResult {
  const ConnectFailed(this.message);
  final String message;
}

/// Tài khoản chưa có kho: nối là TẢI kho trên máy này lên. Cần người dùng xác nhận rồi gọi lại.
final class ConnectNeedsUploadConfirm extends ConnectResult {
  const ConnectNeedsUploadConfirm();
}

/// Mật khẩu tài khoản không mở được bản khóa sẽ có hiệu lực sau khi nối, nên nối ngay sẽ làm lệch hai mật khẩu.
/// Gọi lại với mật khẩu kho: mật khẩu tài khoản được đổi theo nó. [onServer]: mật khẩu cần nhập là của bản khóa
/// trên máy chủ (đổi ở máy khác), nếu không thì là của kho trên máy này.
final class ConnectNeedsVaultPassword extends ConnectResult {
  const ConnectNeedsVaultPassword({required this.onServer});
  final bool onServer;
}

/// Nối kho ĐANG CÓ trên máy với một tài khoản máy chủ: đăng nhập lại, tạo lại tài khoản, hoặc bật đồng bộ lần đầu.
///
/// Mọi kiểm tra chạy trước khi đổi bất cứ thứ gì trên máy hay trong kho trên máy chủ:
/// - Tài khoản đang giữ kho khác thì từ chối.
/// - Tài khoản chưa có kho thì phải được xác nhận mới tải lên.
/// - Nối xong, mật khẩu tài khoản và mật khẩu mở kho là một.
extension VaultReconnect on VaultController {
  Future<ConnectResult> connectServer({
    required String url,
    required String username,
    required String password,
    required bool register,
    String registerCode = '',
    bool uploadConfirmed = false,
    String? vaultPassword,
  }) async {
    final base = url.trim();
    if (!VaultController.isAllowedServerUrl(base)) {
      return ConnectFailed(tr('Địa chỉ máy chủ phải bắt đầu bằng https://'));
    }
    final name = AccountPolicy.checkUsername(username, registering: register);
    if (name == null) return ConnectFailed(AccountPolicy.usernameError(registering: register));
    final vault = _session;
    if (vault == null || phase != Phase.unlocked) return ConnectFailed(tr('Mở khóa kho trước rồi mới kết nối được.'));
    // Kho kiểu cũ không đặt mật khẩu: không có gì để làm mật khẩu tài khoản.
    if (noPassword) return ConnectFailed(tr('Kho này chưa đặt mật khẩu. Đặt mật khẩu trong Cài đặt rồi kết nối.'));
    busy = true;
    _notify();
    try {
      await _writeNow(); // các kiểm tra mật khẩu bên dưới đọc file kho
      if (register) {
        final weak = VaultController.newPasswordError(password);
        if (weak != null) return ConnectFailed(weak);
        if (!await verifyPassphrase(password)) {
          return ConnectFailed(
            tr('Mật khẩu tài khoản phải là mật khẩu đang mở kho trên máy này. Muốn dùng mật khẩu khác thì chuyển sang chỉ dùng trên máy này, đổi mật khẩu kho, rồi tạo tài khoản.'),
          );
        }
        // Hỏi trước khi tạo tài khoản: người dùng hủy thì máy chủ không có gì thêm.
        if (!uploadConfirmed) return const ConnectNeedsUploadConfirm();
      }
      final s = register
          ? await _cfApi.register(base, name, await isoAuthKey(name, password), VaultController._deviceName, registerCode: registerCode.trim())
          : await _cfLogin(base, name, password);
      return await _attach(base, name, password, s, vault, uploadConfirmed: uploadConfirmed, vaultPassword: vaultPassword);
    } on CloudflareApiException catch (e) {
      return ConnectFailed(_apiText(e));
    } on SyncNetworkException catch (e) {
      return ConnectFailed(tr('Không kết nối được máy chủ ({p0}).', {'p0': errorText(e.message)}));
    } on SyncAuthException catch (e) {
      return ConnectFailed(errorText(e.message));
    } on VaultException catch (e) {
      return ConnectFailed(tr('Không mở được kho: {p0}', {'p0': errorText(e.message)}));
    } finally {
      busy = false;
      _notify();
    }
  }

  static String _recoverySlots(VaultHeader header) =>
      jsonEncode([for (final s in header.slots.where((s) => s.type == KeySlotType.recovery)) s.toJson()]);

  Future<ConnectResult> _attach(
    String base,
    String name,
    String password,
    CloudflareSession session,
    VaultSession vault, {
    required bool uploadConfirmed,
    required String? vaultPassword,
  }) async {
    var s = session;
    final remote = CloudflareSync(_cfApi, s, onSession: (n) => s = n);
    var attached = false;
    try {
      final info = await remote.fetchVault();
      if (info != null && info.vaultId != vault.vaultId) {
        return ConnectFailed(tr('Tài khoản này đang giữ một kho khác. Không có gì bị thay đổi. Hãy dùng tài khoản khác.'));
      }
      if (info == null && !uploadConfirmed) return const ConnectNeedsUploadConfirm();

      // Khe khóa có hiệu lực sau lần đồng bộ: bản trên máy chủ, trừ khi máy này mới hơn (khi đó nó được đẩy lên).
      final header = info == null ? null : VaultHeader.fromJson(info.header);
      final onServer = header != null && vault.slotsRev <= header.slotsRev;
      final target = vaultPassword ?? password;
      if (onServer) {
        final VaultSession probe;
        try {
          probe = await isoOpenHeaderPassphrase(info!.header, target);
        } on AuthenticationFailedException {
          return vaultPassword == null
              ? const ConnectNeedsVaultPassword(onServer: true)
              : ConnectFailed(tr('Mật khẩu này không mở được kho.'));
        }
        // Header không có MAC thì chỉ tin khi khe mã khôi phục giống hệt khe trên máy: người chỉ có token bỏ được
        // MAC đi rồi làm hỏng khe đó. Khe mật khẩu thì đã chứng minh bằng việc mở được ra đúng khóa kho.
        if (await probe.checkSlots(header) == SlotsTrust.missing && _recoverySlots(header) != _recoverySlots(vault.header)) {
          probe.close();
          return ConnectFailed(errorText(const UntrustedSlotsException().message));
        }
        final mine = vault.exportKey(), theirs = probe.exportKey();
        final sameKey = base64Encode(mine) == base64Encode(theirs);
        mine.fillRange(0, mine.length, 0);
        theirs.fillRange(0, theirs.length, 0);
        probe.close();
        if (!sameKey) {
          return ConnectFailed(tr('Kho trên máy chủ đã đổi khóa mã hóa nên không gộp được với kho trên máy này. Xuất bản sao lưu, đăng xuất rồi đăng nhập lại.'));
        }
      } else if (!await verifyPassphrase(target)) {
        return vaultPassword == null
            ? const ConnectNeedsVaultPassword(onServer: false)
            : ConnectFailed(tr('Mật khẩu này không mở được kho.'));
      }
      final passwordChanged = onServer && !await verifyPassphrase(target);
      final recoveryChanged = onServer && _recoverySlots(header) != _recoverySlots(vault.header);
      if (!identical(_session, vault)) return ConnectFailed(tr('Kho vừa bị khóa. Mở khóa rồi thử lại.'));

      var accountPasswordChanged = false;
      if (target != password) {
        // Đổi mật khẩu tài khoản theo mật khẩu kho. Máy chủ đăng xuất các thiết bị khác.
        final current = await isoAuthKey(name, password);
        final fresh = await isoAuthKey(name, target);
        if (current != fresh) {
          await remote.changeAuthKey(current, fresh);
          accountPasswordChanged = true;
        }
      }

      // Chờ lần đồng bộ bằng phiên cũ kết thúc, để nó không ghi đè trạng thái của phiên mới.
      _syncTimer?.cancel();
      await _syncRun?.timeout(Timing.disableSyncWait, onTimeout: () {}).catchError((Object _) {});
      if (!identical(_session, vault)) {
        return ConnectFailed(
          accountPasswordChanged
              ? tr('Kho vừa bị khóa. Mật khẩu tài khoản đã đổi theo mật khẩu kho: mở khóa rồi đăng nhập bằng mật khẩu đó.')
              : tr('Kho vừa bị khóa. Mở khóa rồi thử lại.'),
        );
      }
      if (onServer) {
        await vault.adoptSlotsFrom(header, includeSame: true, authenticated: true);
        await _writeNow();
      }
      // Đúng tài khoản cũ thì giữ mốc đồng bộ (gộp ba chiều như thường). Tài khoản khác thì gộp lại từ đầu.
      final sameAccount = info != null && cfSession?.accountId == s.accountId;
      await _saveCfSession(s);
      attached = true;
      provider = CloudflareSync(_cfApi, s, onSession: _saveCfSession);
      if (!sameAccount) {
        _syncState = const SyncState();
        await _syncStateFile.delete();
      }
      await _server.remember(base);
      await _setSessionRejected(false);
      await _updateSettings(
        () => _syncTarget = ServerTarget(url: base, username: s.username.isEmpty ? name : s.username),
      );
      syncStatus = SyncStatus.idle;
      syncError = null;
      // Máy chủ có thể không còn lịch sử đã gửi trước đây. Gửi lại hết; máy chủ bỏ qua dòng đã có.
      await _unlockStore?.resendAll(vault);
      _notify();
      await syncNow();
      _registerResetKey(target);
      return ConnectDone(passwordChanged: passwordChanged, recoveryChanged: recoveryChanged, syncError: syncError);
    } finally {
      // Không nối thì gỡ phiên vừa tạo, để máy chủ không giữ thiết bị thừa.
      if (!attached) {
        try {
          await _cfApi.logout(s);
        } on Object {
          // Không gỡ được thì phiên tự hết hạn.
        }
      }
    }
  }
}
