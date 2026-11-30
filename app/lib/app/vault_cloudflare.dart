part of 'vault_controller.dart';

/// Tài khoản máy chủ VanKey (hoặc máy chủ tự dựng): đăng ký, đăng nhập, tải kho về, thiết bị, đăng xuất.
extension VaultCloudflare on VaultController {
  // ---- Cloudflare ----

  Future<void> _restoreCloudflare() async {
    if (_syncTarget is! ServerTarget) return;
    try {
      final raw = await VaultController._secure.read(VaultController._cfKey);
      if (raw == null) {
        syncStatus = SyncStatus.error;
        syncError = tr('Cần đăng nhập lại vào máy chủ.');
        return;
      }
      cfSession = CloudflareSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      // Phiên tạo bằng địa chỉ phụ (mặc định của bản trước): chuyển sang địa chỉ chính.
      if (cfSession!.baseUrl == ServerPolicy.backupUrl) {
        await _saveCfSession(cfSession!.withBaseUrl(ServerPolicy.defaultUrl));
      }
      provider = CloudflareSync(_cfApi, cfSession!, onSession: _saveCfSession);
    } on Object {
      syncStatus = SyncStatus.error;
      syncError = tr('Cần đăng nhập lại vào máy chủ.');
    }
  }

  /// Lưu phiên máy chủ vào kho an toàn. Được chờ xong sau mỗi lần làm mới token: nếu app bị tắt trước khi lưu,
  /// lần mở sau sẽ gửi refresh token đã bị thay và máy chủ có thể gỡ thiết bị này.
  Future<void> _saveCfSession(CloudflareSession s) async {
    cfSession = s;
    // Không lưu được thì phiên vẫn dùng được tới khi tắt app.
    await VaultController._secure.write(VaultController._cfKey, jsonEncode(s.toJson()));
  }

  /// Đăng nhập (hoặc đăng ký) tài khoản máy chủ và bật đồng bộ. Trả về thông báo lỗi, hoặc null nếu thành công.
  Future<String?> signInCloudflare({
    required String url,
    required String username,
    required String password,
    required bool register,
    String registerCode = '',
  }) async {
    final base = url.trim();
    if (!VaultController.isAllowedServerUrl(base)) {
      return tr('Địa chỉ máy chủ phải bắt đầu bằng https://');
    }
    final name = AccountPolicy.normalizeUsername(username);
    if (name == null) return _badUsername;
    if (register) {
      final weak = VaultController.newPasswordError(password);
      if (weak != null) return weak;
    }
    try {
      final s = register
          ? await _cfApi.register(
              base,
              name,
              await isoAuthKey(name, password),
              VaultController._deviceName,
              registerCode: registerCode.trim(),
            )
          : await _cfLogin(base, name, password);
      await _saveCfSession(s);
      await _server.remember(base);
      await _updateSettings(
        () => _syncTarget = ServerTarget(url: base, username: s.username.isEmpty ? name : s.username),
      );
      provider = CloudflareSync(_cfApi, s, onSession: _saveCfSession);
      syncStatus = SyncStatus.idle;
      _syncState = const SyncState();
      _notify();
      unawaited(syncNow());
      return null;
    } on CloudflareApiException catch (e) {
      return _apiText(e);
    } on SyncNetworkException catch (e) {
      return tr('Không kết nối được máy chủ ({p0}).', {'p0': e.message});
    }
  }

  String get _badUsername => AccountPolicy.usernameError;

  /// Đăng nhập máy chủ. Tài khoản tạo trước khi mật khẩu được chuẩn hóa NFKC có thể đang dùng khóa cũ: thử khóa cũ,
  /// đúng thì đổi khóa trên máy chủ sang khóa mới để từ đó mọi thiết bị (mọi kiểu bàn phím) đều đăng nhập được.
  Future<CloudflareSession> _cfLogin(
    String base,
    String name,
    String password,
  ) async {
    final key = await isoAuthKey(name, password);
    try {
      return await _cfApi.login(base, name, key, VaultController._deviceName);
    } on CloudflareApiException catch (e) {
      if (e.code != ApiErrorCode.invalidCredentials ||
          !CloudflareApi.hasLegacyAuthKey(password)) {
        rethrow;
      }
      final legacy = await isoLegacyAuthKey(name, password);
      final CloudflareSession s;
      try {
        s = await _cfApi.login(base, name, legacy, VaultController._deviceName);
      } on CloudflareApiException {
        throw e; // báo lỗi của lần thử chính
      }
      try {
        final sync = CloudflareSync(_cfApi, s);
        await sync.changeAuthKey(legacy, key);
        return sync.session; // phiên có thể đã được làm mới trong lúc đổi
      } on Object {
        return s; // chưa chuyển được thì lần sau thử lại; vẫn đăng nhập được bằng khóa cũ
      }
    }
  }

  /// Gọi thao tác cần nhập lại mật khẩu; máy chủ báo sai mà mật khẩu có dạng cũ khác thì thử lại bằng khóa cũ.
  Future<void> _withLegacyKey(
    String user,
    String password,
    Future<void> Function(String authKey) call,
  ) async {
    try {
      await call(await isoAuthKey(user, password));
    } on CloudflareApiException catch (e) {
      if (e.code != ApiErrorCode.wrongPassword ||
          !CloudflareApi.hasLegacyAuthKey(password)) {
        rethrow;
      }
      try {
        await call(await isoLegacyAuthKey(user, password));
      } on CloudflareApiException {
        throw e;
      }
    }
  }

  String _apiText(CloudflareApiException e) => e.retryAfter != null
      ? tr('{p0} (chờ {p1} giây)', {'p0': e.message, 'p1': e.retryAfter!})
      : e.message;

  /// Tạo tài khoản máy chủ VÀ kho mới bằng MỘT mật khẩu: đăng ký → tạo kho → (sau khi lưu mã khôi phục) đẩy kho lên.
  /// Trả về lỗi hiển thị, hoặc null nếu thành công (khi đó [pendingRecovery] có mã khôi phục cần người dùng lưu).
  Future<String?> signUpWithServer({
    required String url,
    required String username,
    required String password,
    String registerCode = '',
  }) async {
    final base = url.trim();
    if (!VaultController.isAllowedServerUrl(base)) {
      return tr('Địa chỉ máy chủ phải bắt đầu bằng https://');
    }
    final name = AccountPolicy.normalizeUsername(username);
    if (name == null) return _badUsername;
    final weak = VaultController.newPasswordError(password);
    if (weak != null) return weak;
    busy = true;
    error = null;
    _notify();
    try {
      final authKey = await isoAuthKey(name, password);
      final s = await _cfApi.register(
        base,
        name,
        authKey,
        VaultController._deviceName,
        registerCode: registerCode.trim(),
      );
      return await _createVaultForAccount(base, name, password, s);
    } on CloudflareApiException catch (e) {
      return _apiText(e);
    } on SyncNetworkException catch (e) {
      return tr('Không kết nối được máy chủ ({p0}).', {'p0': e.message});
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Tạo kho mới cho tài khoản vừa đăng ký (hoặc tài khoản chưa có kho trên máy chủ), mở bằng chính [password].
  Future<String?> _createVaultForAccount(
    String base,
    String username,
    String password,
    CloudflareSession s,
  ) async {
    try {
      final (session, recovery) = await isoCreateCalibrated(password);
      session.payload = const VaultData().toJson();
      _session = session;
      await _writeNow();
      await _saveCfSession(s);
      await _server.remember(base);
      await _updateSettings(
        () => _syncTarget = ServerTarget(url: base, username: s.username.isEmpty ? username : s.username),
      );
      provider = CloudflareSync(_cfApi, s, onSession: _saveCfSession);
      syncStatus = SyncStatus.idle;
      _syncState = const SyncState();
      await _remember();
      pendingRecovery = recovery.formatted;
      return null;
    } on Object catch (e) {
      return tr('Không tạo được kho: {p0}', {'p0': e});
    }
  }

  /// Đăng nhập bằng tên đăng nhập và mật khẩu. Kho trên máy chủ được mở bằng chính mật khẩu đó.
  /// [vaultMismatch] = true khi đăng nhập được nhưng mật khẩu không mở được kho (kho đặt mật khẩu khác từ trước).
  Future<({String? error, bool vaultMismatch})> signInWithServer({
    required String url,
    required String username,
    required String password,
  }) async {
    final base = url.trim();
    if (!VaultController.isAllowedServerUrl(base)) {
      return (
        error: tr('Địa chỉ máy chủ phải bắt đầu bằng https://'),
        vaultMismatch: false,
      );
    }
    final name = AccountPolicy.normalizeUsername(username);
    if (name == null) {
      return (
        error: tr('Tên đăng nhập hoặc mật khẩu không đúng'),
        vaultMismatch: false,
      );
    }
    busy = true;
    error = null;
    _notify();
    try {
      var s = await _cfLogin(base, name, password);
      final remote = CloudflareSync(_cfApi, s, onSession: (n) => s = n);
      final info = await remote.fetchVault();
      if (info == null) {
        // Tài khoản có nhưng chưa có kho (lần tạo trước dở dang): tạo kho mới bằng mật khẩu này.
        return (
          error: await _createVaultForAccount(base, name, password, s),
          vaultMismatch: false,
        );
      }
      final VaultSession session;
      final SyncOutcome downloaded;
      try {
        session = await isoOpenHeaderPassphrase(info.header, password);
        downloaded = await _download(remote, session);
      } on AuthenticationFailedException {
        await _cfApi.logout(s);
        return (
          error: tr(
            'Đăng nhập được, nhưng mật khẩu này không mở được kho. Kho có thể đang dùng mật khẩu khác.',
          ),
          vaultMismatch: true,
        );
      } on VaultException catch (e) {
        await _cfApi.logout(s);
        return (
          error: tr('Không mở được kho: {p0}', {'p0': e.message}),
          vaultMismatch: false,
        );
      }
      await _adoptDownloadedVault(base, name, s, session, downloaded);
      await _remember();
      return (error: null, vaultMismatch: false);
    } on CloudflareApiException catch (e) {
      return (error: _apiText(e), vaultMismatch: false);
    } on SyncNetworkException catch (e) {
      return (
        error: tr('Không kết nối được máy chủ ({p0}).', {'p0': e.message}),
        vaultMismatch: false,
      );
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Tải mọi mục của kho trên máy chủ về một phiên vừa mở từ header.
  Future<SyncOutcome> _download(CloudflareSync remote, VaultSession session) async {
    try {
      return await RecordSyncService(remote).sync(session: session, local: const VaultData());
    } on SyncConflictException {
      throw const SyncNetworkException('kho đang được ghi từ nơi khác, thử lại sau');
    }
  }

  /// Dùng kho vừa tải từ máy chủ làm kho trên máy này và vào app.
  Future<void> _adoptDownloadedVault(
    String base,
    String username,
    CloudflareSession s,
    VaultSession session,
    SyncOutcome downloaded,
  ) async {
    _session = session;
    session.payload = downloaded.data.toJson();
    await VaultStorage.writeAtomic(_file, await session.save());
    await _saveCfSession(s);
    await _server.remember(base);
    await _updateSettings(
      () => _syncTarget = ServerTarget(url: base, username: s.username.isEmpty ? username : s.username),
    );
    provider = CloudflareSync(_cfApi, s, onSession: _saveCfSession);
    syncStatus = SyncStatus.idle;
    _syncState = downloaded.state;
    await _saveSyncState();
    data = downloaded.data;
    data.observeVersions(clock);
    noPassword = false;
    _markVerified();
    phase = Phase.unlocked;
    await _logUnlock(UnlockMethod.signIn);
    _scheduleSync();
    _scheduleNotifications();
  }

  /// Phiên đồng bộ Cloudflare đang dùng (tự làm mới token), hoặc một phiên mới từ [cfSession].
  CloudflareSync get _cfSync {
    final p = provider;
    return p is CloudflareSync
        ? p
        : CloudflareSync(_cfApi, cfSession!, onSession: _saveCfSession);
  }

  Future<List<CloudflareDevice>> cloudflareDevices() => _cfSync.devices();

  Future<void> revokeCloudflareDevice(String id) => _cfSync.revokeDevice(id);

  /// Đăng xuất tài khoản máy chủ: gỡ thiết bị, xóa kho trên máy này và về màn đăng nhập.
  /// Đồng bộ trước; nếu không đồng bộ được thì trả về `false` và giữ nguyên kho, vì xóa lúc này có thể
  /// làm mất thay đổi chưa lên máy chủ. [force]: người dùng đã chấp nhận mất phần đó.
  Future<bool> signOutCloudflare({bool force = false}) async {
    busy = true;
    _notify();
    try {
      if (!force) {
        await syncNow();
        if (provider is! CloudflareSync || syncStatus != SyncStatus.idle) {
          return false;
        }
      }
      if (cfSession != null) {
        try {
          await _cfSync.logout();
        } on Object {
          // Không có mạng thì vẫn đăng xuất cục bộ.
        }
      }
      await VaultController._secure.delete(VaultController._cfKey);
      cfSession = null;
      await disableSync();
      await _saving;
      await resetVault();
      return true;
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Kho này có gắn với nơi đồng bộ (tài khoản máy chủ, Drive, thư mục) hay chỉ nằm trên máy.
  bool get hasSyncedCopy => cfSession != null || _syncTarget != null;

  /// Đổi tài khoản từ màn khóa: đăng xuất, gỡ kho khỏi máy này và về màn đăng nhập. Bản đã đồng bộ giữ nguyên.
  /// Không đồng bộ trước được (kho đang khóa), nên giao diện phải báo trước phần chưa đồng bộ sẽ mất.
  Future<void> switchAccount() async {
    if (cfSession != null) {
      await signOutCloudflare(force: true);
      return;
    }
    busy = true;
    _notify();
    try {
      await disableSync();
      await resetVault();
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Máy mới: đăng nhập tài khoản rồi tải kho có sẵn về, mở bằng passphrase hoặc mã khôi phục của KHO (không phải mật khẩu tài khoản).
  Future<String?> joinFromCloud({
    required String url,
    required String username,
    required String accountPassword,
    String? vaultPassphrase,
    String? recoveryKey,
  }) async {
    final base = url.trim();
    if (!VaultController.isAllowedServerUrl(base)) {
      return tr('Địa chỉ máy chủ phải bắt đầu bằng https://');
    }
    busy = true;
    _notify();
    try {
      final name = AccountPolicy.normalizeUsername(username);
      if (name == null) return tr('Tên đăng nhập hoặc mật khẩu không đúng');
      var s = await _cfLogin(base, name, accountPassword);
      final remote = CloudflareSync(_cfApi, s, onSession: (n) => s = n);
      final info = await remote.fetchVault();
      if (info == null) {
        await _cfApi.logout(s);
        return tr(
          'Tài khoản này chưa có kho trên máy chủ. Tạo kho ở máy đầu tiên rồi bật đồng bộ.',
        );
      }
      final VaultSession session;
      final SyncOutcome downloaded;
      try {
        if (recoveryKey != null) {
          final rk = RecoveryKey.parse(recoveryKey);
          session = await isoOpenHeaderRecovery(info.header, rk);
        } else {
          session = await isoOpenHeaderPassphrase(info.header, vaultPassphrase ?? '');
        }
        downloaded = await _download(remote, session);
      } on AuthenticationFailedException {
        await _cfApi.logout(s);
        return tr(
          'Sai mật khẩu kho hoặc mã khôi phục (đây là mật khẩu của KHO, khác mật khẩu tài khoản).',
        );
      } on VaultException catch (e) {
        await _cfApi.logout(s);
        return tr('Không mở được kho: {p0}', {'p0': e.message});
      }
      await _adoptDownloadedVault(base, name, s, session, downloaded);
      await _remember();
      return null;
    } on CloudflareApiException catch (e) {
      return _apiText(e);
    } on SyncNetworkException catch (e) {
      return tr('Không kết nối được máy chủ ({p0}).', {'p0': e.message});
    } on InvalidInputException {
      return tr('Mã khôi phục không đúng định dạng');
    } finally {
      busy = false;
      _notify();
    }
  }
}
