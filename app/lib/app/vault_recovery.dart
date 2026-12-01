part of 'vault_controller.dart';

/// Vì sao chưa đặt lại được mật khẩu tài khoản từ thiết bị này.
enum ResetBlock { sessionRejected, offline, serverOld, turnedOff, notRegistered }

/// Cách đặt lại mật khẩu từ thiết bị này khi đã quên mật khẩu hiện tại.
sealed class ResetOption {
  const ResetOption();
}

/// Kho không gắn tài khoản máy chủ: đặt mật khẩu mới được ngay.
final class ResetNow extends ResetOption {
  const ResetNow();
}

/// Tài khoản máy chủ: gửi yêu cầu rồi chờ. [pending]: yêu cầu đang chờ, nếu có.
final class ResetAfterWait extends ResetOption {
  const ResetAfterWait(this.pending);
  final ResetPending? pending;
}

final class ResetBlocked extends ResetOption {
  const ResetBlocked(this.reason);
  final ResetBlock reason;
}

/// Mã khôi phục mới đã tạo nhưng **chưa có hiệu lực**: người dùng lưu mã xong mới gửi đi.
final class RecoveryRotation {
  RecoveryRotation._(this._base, this._session, this.recoveryKey, this._headerVersion, this._password);
  final VaultSession _base;
  final VaultSession _session;
  final String recoveryKey;
  final int _headerVersion;
  final String _password;
}

/// Tên đăng nhập và recovery key đã được máy chủ xác nhận, header đã mở được trên máy này. Chưa có gì thay đổi.
final class RecoveryAttempt {
  RecoveryAttempt._(this.url, this.username, this._key, this._header, this._headerVersion);
  final String url;
  final String username;
  final RecoveryKey _key;
  final VaultSession _header;
  final int _headerVersion;
}

/// Mật khẩu và mã khôi phục mới đã chuẩn bị, **chưa gửi**. [recoveryKey] phải được người dùng lưu trước khi gửi.
final class RecoveryPlan {
  RecoveryPlan._(this._attempt, this._session, this._key, this._password, this._authKey);
  RecoveryAttempt _attempt;
  VaultSession _session;
  final RecoveryKey _key;
  final String _password;
  final String _authKey;
  String get recoveryKey => _key.formatted;
}

/// Quên mật khẩu: khôi phục bằng recovery key qua máy chủ, đặt lại từ thiết bị còn mở được kho, và các lời nhắc phòng
/// quên.
extension VaultRecovery on VaultController {
  CloudflareSync? get _serverSync {
    final p = provider;
    return p is CloudflareSync ? p : null;
  }

  /// Chạy một thao tác với máy chủ, trả lời báo lỗi đã dịch hoặc `null`.
  Future<String?> _serverCall(Future<void> Function() op) async {
    try {
      await op();
      return null;
    } on Object catch (e) {
      return _recoveryError(e);
    }
  }

  Future<String> _recoveryError(Object e) async {
    switch (e) {
      case CloudflareApiException(code: ApiErrorCode.notFound):
        return tr('Máy chủ chưa hỗ trợ chức năng này, cần cập nhật máy chủ.');
      case CloudflareApiException():
        return _apiText(e);
      case SyncNetworkException():
        return tr('Không kết nối được máy chủ ({p0}).', {'p0': errorText(e.message)});
      case SyncAuthException():
        await _setSessionRejected(true);
        return errorText(e.message);
      case SyncConflictException():
        return tr('Kho trên máy chủ vừa thay đổi. Thử lại.');
      case VaultException():
        return errorText(e.message);
      default:
        return tr('Không thực hiện được: {p0}', {'p0': e});
    }
  }

  /// Chờ lần đồng bộ đang chạy rồi đồng bộ lại, để header trên máy và trên máy chủ khớp nhau trước khi đổi khe.
  Future<void> _settleSync() async {
    _syncTimer?.cancel();
    await _syncRun?.catchError((Object _) {});
    await syncNow();
  }

  // ---- Đặt lại từ thiết bị còn mở được kho ----

  /// Đăng ký mã kiểm tra vault key khi đang có mật khẩu trong tay, nếu tài khoản chưa có và người dùng không tắt.
  /// Chạy nền, mọi lỗi được bỏ qua: lần sau có mật khẩu thì thử lại.
  void _registerResetKey(String password) {
    final p = _serverSync;
    final s = _session;
    final user = _serverUsername;
    if (p == null || s == null || user == null || _resetRegistrationRefused) return;
    bool current() => identical(provider, p) && identical(_session, s) && !s.isClosed;
    _resetRegistration = () async {
      try {
        final status = await p.resetStatus();
        if (status.registered || status.off || !current()) return;
        final proof = await s.resetAuthKey(user);
        await _withLegacyKey(user, password, (authKey) async {
          if (current()) await p.enableReset(authKey, proof);
        });
      } on CloudflareApiException catch (e) {
        if (e.code == ApiErrorCode.wrongPassword) _resetRegistrationRefused = true;
      } on Object {
        // Mất mạng, máy chủ bản cũ hoặc kho vừa khóa.
      }
    }();
  }

  Future<ResetOption> resetOption() async {
    if (!signedInToServer) return const ResetNow();
    final p = _serverSync;
    if (sessionRejected || p == null) return const ResetBlocked(ResetBlock.sessionRejected);
    final ResetStatus status;
    try {
      status = await p.resetStatus();
    } on CloudflareApiException catch (e) {
      return ResetBlocked(e.code == ApiErrorCode.notFound ? ResetBlock.serverOld : ResetBlock.offline);
    } on SyncAuthException {
      await _setSessionRejected(true);
      return const ResetBlocked(ResetBlock.sessionRejected);
    } on Object {
      return const ResetBlocked(ResetBlock.offline);
    }
    resetPending = status.pending;
    _notify();
    if (status.off) return const ResetBlocked(ResetBlock.turnedOff);
    if (!status.registered) return const ResetBlocked(ResetBlock.notRegistered);
    return ResetAfterWait(status.pending);
  }

  Future<String?> requestPasswordReset() {
    final p = _serverSync, s = _session, user = _serverUsername;
    if (p == null || s == null || user == null) return Future.value(tr('Chưa đăng nhập tài khoản máy chủ.'));
    return _serverCall(() async {
      resetPending = await p.requestReset(await s.resetAuthKey(user));
      _notify();
    });
  }

  /// Hủy yêu cầu đang chờ: bằng mật khẩu (yêu cầu của thiết bị nào cũng được), hoặc không cần mật khẩu nếu chính thiết
  /// bị này đã gửi.
  Future<String?> cancelPasswordReset({String? password}) {
    final p = _serverSync, s = _session, user = _serverUsername;
    if (p == null || s == null || user == null) return Future.value(tr('Chưa đăng nhập tài khoản máy chủ.'));
    return _serverCall(() async {
      if (password != null) {
        await _withLegacyKey(user, password, (k) => p.cancelReset(authKey: k));
      } else {
        await p.cancelReset(resetAuthKey: await s.resetAuthKey(user));
      }
      resetPending = null;
      _notify();
    });
  }

  /// Hết thời gian chờ: đặt mật khẩu mới. Kho trên máy chỉ đổi sau khi máy chủ đã đổi.
  Future<String?> completePasswordReset(String next) async {
    final weak = VaultController.newPasswordError(next);
    if (weak != null) return weak;
    final p = _serverSync, s = _session, user = _serverUsername;
    if (p == null || s == null || user == null) return tr('Chưa đăng nhập tài khoản máy chủ.');
    await _settleSync();
    if (!identical(_session, s)) return tr('Kho vừa bị khóa. Mở khóa rồi thử lại.');
    VaultSession? updated;
    try {
      final info = await p.fetchVault();
      if (info == null || info.vaultId != s.vaultId) return tr('Kho trên máy chủ không khớp với kho trên máy này.');
      updated = await isoRewrap(s, next, Argon2Params.standard);
      await updated.outrankSlots(VaultHeader.fromJson(info.header).slotsRev);
      final authKey = await isoAuthKey(user, next);
      try {
        await p.completeReset(resetAuthKey: await s.resetAuthKey(user), newAuthKey: authKey, header: updated.serverHeaderJson, headerVersion: info.headerVersion);
      } on Object catch (e) {
        // Máy chủ có thể đã đổi mà phản hồi không về: đăng nhập thử bằng mật khẩu mới để biết.
        final unknown = e is SyncNetworkException || (e is CloudflareApiException && e.code == ApiErrorCode.noReset);
        if (!unknown || !await _passwordIs(p.session.baseUrl, user, authKey)) rethrow;
      }
    } on Object catch (e) {
      updated?.close();
      return _recoveryError(e);
    }
    if (!identical(_session, s)) {
      updated.close();
      return tr('Mật khẩu tài khoản đã đổi. Mở khóa lại để máy này nhận mật khẩu mới.');
    }
    s.close();
    _session = updated..payload = data.toJson();
    resetPending = null;
    await _afterPasswordChange();
    await _settleSync();
    return null;
  }

  Future<bool> _passwordIs(String url, String user, String authKey) async {
    try {
      await _cfApi.logout(await _cfApi.login(url, user, authKey, VaultController._deviceName));
      return true;
    } on Object {
      return false;
    }
  }

  /// Bật hoặc tắt việc đặt lại từ thiết bị còn kho cho tài khoản.
  Future<String?> setVaultResetEnabled(bool on, String password) {
    final p = _serverSync, s = _session, user = _serverUsername;
    if (p == null || s == null || user == null) return Future.value(tr('Chưa đăng nhập tài khoản máy chủ.'));
    return _serverCall(() async {
      if (on) {
        final proof = await s.resetAuthKey(user);
        await _withLegacyKey(user, password, (k) => p.enableReset(k, proof));
        _resetRegistrationRefused = false;
      } else {
        await _withLegacyKey(user, password, p.disableReset);
      }
      resetPending = null;
      _notify();
    });
  }

  // ---- Khôi phục bằng recovery key: quản lý ----

  Future<({bool? enabled, String? error})> accountRecoveryStatus() async {
    final p = _serverSync;
    if (p == null) return (enabled: null, error: tr('Chưa đăng nhập tài khoản máy chủ.'));
    try {
      return (enabled: await p.recoveryEnabled(), error: null);
    } on Object catch (e) {
      return (enabled: null, error: await _recoveryError(e));
    }
  }

  Future<String?> disableAccountRecovery(String password) {
    final p = _serverSync, user = _serverUsername;
    if (p == null || user == null) return Future.value(tr('Chưa đăng nhập tài khoản máy chủ.'));
    return _serverCall(() => _withLegacyKey(user, password, p.disableRecovery));
  }

  /// Dùng khi tạo tài khoản: [recovery] là mã vừa tạo cùng kho. `false` nếu máy chủ chưa nhận.
  Future<bool> _enableRecoveryFor(String user, String authKey, String recovery) async {
    final p = _serverSync;
    if (p == null) return false;
    try {
      await p.enableRecovery(authKey, await AccountKeys.recoveryAuthKey(user, RecoveryKey.parse(recovery)));
      return true;
    } on Object {
      return false;
    }
  }

  /// Bật bằng recovery key đang dùng (người dùng nhập lại mã đã lưu).
  Future<String?> enableAccountRecoveryWithKey(String password, String recoveryText) async {
    final p = _serverSync, user = _serverUsername;
    if (p == null || user == null) return tr('Chưa đăng nhập tài khoản máy chủ.');
    await _settleSync();
    if (!await _verifyRecovery(recoveryText)) return tr('Recovery key này không mở được kho. Có thể bạn đã tạo mã mới sau đó.');
    // Mã phải mở được kho trên máy chủ, nên hai bên phải khớp nhau.
    if (syncStatus != SyncStatus.idle) return syncError ?? tr('Chưa đồng bộ được. Thử lại sau.');
    if (serverKeysUntrusted) return errorText(const UntrustedSlotsException().message);
    return _serverCall(() async {
      final proof = await AccountKeys.recoveryAuthKey(user, RecoveryKey.parse(recoveryText));
      await _withLegacyKey(user, password, (k) => p.enableRecovery(k, proof));
      await _noteChecked(PreventionPolicy.recovery);
    });
  }

  /// Tạo mã mới mà **giữ** (hoặc bật) khôi phục: bước 1, chưa đổi gì.
  Future<({RecoveryRotation? rotation, String? error})> prepareRecoveryRotation(String password) async {
    final p = _serverSync, s = _session;
    if (p == null || s == null) return (rotation: null, error: tr('Chưa đăng nhập tài khoản máy chủ.'));
    // Báo sai mật khẩu ngay, trước khi người dùng chép mã mới.
    if (!await verifyPassphrase(password)) return (rotation: null, error: tr('Mật khẩu không đúng'));
    await _settleSync();
    if (!identical(_session, s) || syncStatus != SyncStatus.idle) {
      return (rotation: null, error: syncError ?? tr('Chưa đồng bộ được. Thử lại sau.'));
    }
    try {
      final info = await p.fetchVault();
      if (info == null || info.vaultId != s.vaultId) return (rotation: null, error: tr('Kho trên máy chủ không khớp với kho trên máy này.'));
      final (copy, key) = await isoWithNewRecovery(s);
      await copy.outrankSlots(VaultHeader.fromJson(info.header).slotsRev);
      return (rotation: RecoveryRotation._(s, copy, key.formatted, info.headerVersion, password), error: null);
    } on Object catch (e) {
      return (rotation: null, error: await _recoveryError(e));
    }
  }

  /// Bước 2, sau khi người dùng xác nhận đã lưu mã: máy chủ đổi header và mã kiểm tra cùng lúc, rồi mới ghi kho.
  Future<String?> commitRecoveryRotation(RecoveryRotation r) async {
    final p = _serverSync, user = _serverUsername;
    if (p == null || user == null || !identical(_session, r._base)) return tr('Kho vừa bị khóa. Mở khóa rồi thử lại.');
    _syncTimer?.cancel();
    await _syncRun?.catchError((Object _) {});
    final proof = await AccountKeys.recoveryAuthKey(user, RecoveryKey.parse(r.recoveryKey));
    try {
      try {
        await _withLegacyKey(user, r._password, (k) => p.enableRecovery(k, proof, header: r._session.serverHeaderJson, headerVersion: r._headerVersion));
      } on SyncNetworkException {
        if (!await _recoveryAccepts(p.session.baseUrl, user, proof)) rethrow;
      }
    } on Object catch (e) {
      return _recoveryError(e);
    }
    if (!identical(_session, r._base)) return tr('Mã mới đã có hiệu lực. Mở khóa lại để máy này nhận mã.');
    r._base.close();
    _session = r._session..payload = data.toJson();
    await _writeNow();
    await _noteChecked(PreventionPolicy.recovery);
    _notify();
    await _settleSync();
    return null;
  }

  Future<bool> _recoveryAccepts(String url, String user, String proof) async {
    try {
      await _cfApi.recoverBegin(url, user, proof);
      return true;
    } on Object {
      return false;
    }
  }

  // ---- Khôi phục bằng recovery key: đặt mật khẩu mới ----

  /// Bước 1: xác nhận tên đăng nhập và recovery key, mở header trên máy. Dùng được cả trên máy mới lẫn máy còn kho
  /// (đang mở bằng recovery key).
  Future<({RecoveryAttempt? attempt, String? error})> beginAccountRecovery({required String url, required String username, required String recoveryText}) async {
    ({RecoveryAttempt? attempt, String? error}) fail(String message) => (attempt: null, error: message);
    final base = url.trim();
    if (!VaultController.isAllowedServerUrl(base)) return fail(tr('Địa chỉ máy chủ phải bắt đầu bằng https://'));
    final name = AccountPolicy.normalizeUsername(username);
    if (name == null) return fail(_badUsername);
    final RecoveryKey key;
    try {
      key = RecoveryKey.parse(recoveryText);
    } on VaultException {
      return fail(tr('Recovery key không đúng định dạng'));
    }
    busy = true;
    _notify();
    try {
      final info = await _cfApi.recoverBegin(base, name, await AccountKeys.recoveryAuthKey(name, key));
      final VaultSession header;
      try {
        header = await isoOpenHeaderRecovery(info.header, key);
      } on AuthenticationFailedException {
        return fail(tr('Recovery key này không mở được kho trên máy chủ.'));
      }
      final local = _session;
      if (local != null) {
        final mine = local.exportKey(), theirs = header.exportKey();
        final same = local.vaultId == header.vaultId && base64Encode(mine) == base64Encode(theirs);
        mine.fillRange(0, mine.length, 0);
        theirs.fillRange(0, theirs.length, 0);
        if (!same) {
          header.close();
          return fail(tr('Tài khoản này đang giữ một kho khác. Không có gì bị thay đổi. Hãy dùng tài khoản khác.'));
        }
      }
      return (attempt: RecoveryAttempt._(base, name, key, header, info.headerVersion), error: null);
    } on Object catch (e) {
      return fail(await _recoveryError(e));
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Bước 2: tạo header với mật khẩu mới và một recovery key mới. Chưa gửi gì.
  Future<({RecoveryPlan? plan, String? error})> prepareAccountRecovery(RecoveryAttempt attempt, String password) async {
    final weak = VaultController.newPasswordError(password);
    if (weak != null) return (plan: null, error: weak);
    try {
      final (session, key) = await _newSlots(attempt, password, null);
      return (plan: RecoveryPlan._(attempt, session, key, password, await isoAuthKey(attempt.username, password)), error: null);
    } on Object catch (e) {
      return (plan: null, error: await _recoveryError(e));
    }
  }

  Future<(VaultSession, RecoveryKey)> _newSlots(RecoveryAttempt attempt, String password, RecoveryKey? use) async {
    final rewrapped = await isoRewrap(attempt._header, password, Argon2Params.standard);
    final (session, key) = await isoWithNewRecovery(rewrapped, use);
    rewrapped.close();
    await session.outrankSlots(_session?.slotsRev ?? 0);
    return (session, key);
  }

  /// Bước 3, sau khi người dùng xác nhận đã lưu [RecoveryPlan.recoveryKey]. Trả lời báo lỗi, hoặc `null` khi đã xong.
  Future<String?> completeAccountRecovery(RecoveryPlan plan) async {
    busy = true;
    error = null;
    _notify();
    try {
      final session = await _submitRecovery(plan);
      if (_session == null) {
        await _recoverOntoNewDevice(plan, session);
      } else {
        await _recoverOntoThisVault(plan, session);
      }
      await _noteChecked(PreventionPolicy.password);
      await _noteChecked(PreventionPolicy.recovery);
      _registerResetKey(plan._password);
      return null;
    } on Object catch (e) {
      return _recoveryError(e);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<CloudflareSession> _submitRecovery(RecoveryPlan plan, {bool retried = false}) async {
    final a = plan._attempt;
    final oldProof = await AccountKeys.recoveryAuthKey(a.username, a._key);
    final newProof = await AccountKeys.recoveryAuthKey(a.username, plan._key);
    try {
      return await _cfApi.recoverComplete(
        a.url,
        username: a.username,
        recoveryAuthKey: oldProof,
        newAuthKey: plan._authKey,
        newRecoveryAuthKey: newProof,
        header: plan._session.serverHeaderJson,
        headerVersion: a._headerVersion,
        deviceName: VaultController._deviceName,
      );
    } on Object catch (e) {
      final code = e is CloudflareApiException ? e.code : null;
      // Máy chủ có thể đã đổi mà phản hồi không về (lần này hoặc lần trước): mã mới được nhận nghĩa là đã đổi.
      if ((e is SyncNetworkException || code == ApiErrorCode.invalidRecovery) && await _recoveryAccepts(a.url, a.username, newProof)) {
        return _cfApi.login(a.url, a.username, plan._authKey, VaultController._deviceName);
      }
      if (code != ApiErrorCode.conflict || retried) rethrow;
      // Header vừa đổi ở nơi khác: làm lại từ header mới, giữ mật khẩu và mã người dùng đã lưu.
      final info = await _cfApi.recoverBegin(a.url, a.username, oldProof);
      final fresh = RecoveryAttempt._(a.url, a.username, a._key, await isoOpenHeaderRecovery(info.header, a._key), info.headerVersion);
      final (session, _) = await _newSlots(fresh, plan._password, plan._key);
      plan
        .._attempt = fresh
        .._session = session;
      return _submitRecovery(plan, retried: true);
    }
  }

  Future<void> _recoverOntoNewDevice(RecoveryPlan plan, CloudflareSession session) async {
    var s = session;
    final remote = CloudflareSync(_cfApi, s, onSession: (n) => s = n);
    final downloaded = await _download(remote, plan._session);
    await _adoptDownloadedVault(plan._attempt.url, plan._attempt.username, s, plan._session, downloaded, method: UnlockMethod.recoveryReset);
    await _remember();
  }

  /// Máy còn kho: giữ dữ liệu trên máy (gồm thay đổi chưa gửi), nhận khe khóa mới rồi đồng bộ để gộp.
  Future<void> _recoverOntoThisVault(RecoveryPlan plan, CloudflareSession s) async {
    final vault = _session!;
    _syncTimer?.cancel();
    await _syncRun?.timeout(Timing.disableSyncWait, onTimeout: () {}).catchError((Object _) {});
    await vault.adoptSlotsFrom(plan._session.header, includeSame: true, authenticated: true);
    final sameAccount = cfSession?.accountId == s.accountId;
    await _saveCfSession(s);
    provider = CloudflareSync(_cfApi, s, onSession: _saveCfSession);
    if (!sameAccount) {
      _syncState = const SyncState();
      await _syncStateFile.delete();
    }
    await _server.remember(plan._attempt.url);
    await _setSessionRejected(false);
    await _updateSettings(
      () => _syncTarget = ServerTarget(url: plan._attempt.url, username: s.username.isEmpty ? plan._attempt.username : s.username),
    );
    syncStatus = SyncStatus.idle;
    syncError = null;
    resetPending = null;
    await _afterPasswordChange();
    await _unlockStore?.record(vault, [_unlockEvent(UnlockMethod.recoveryReset)]);
    await _unlockStore?.resendAll(vault);
    await syncNow();
  }

  // ---- Lời nhắc phòng quên ----

  /// Kho vừa mở lần đầu bằng bản có lời nhắc: tính thời gian từ bây giờ.
  Future<void> _startChecks() {
    final missing = [for (final k in PreventionPolicy.all) if (!_settings.checks.containsKey(k)) k];
    if (missing.isEmpty) return Future<void>.value();
    final now = DateTime.now();
    return _updateSettings(() => _settings.checks = {..._settings.checks, for (final k in missing) k: now});
  }

  /// Ghi mốc vừa kiểm tra [what]. Lời nhắc tính theo ngày, nên mốc còn mới thì không ghi lại: mở khóa không phải ghi
  /// thêm file mỗi lần.
  Future<void> _noteChecked(String what) {
    final now = DateTime.now();
    final last = _settings.checks[what];
    final snoozed = _settings.checks.containsKey(PreventionPolicy.snoozeKey(what));
    final age = last == null ? null : now.difference(last);
    if (!snoozed && age != null && !age.isNegative && age < PreventionPolicy.noteEvery) return Future<void>.value();
    return _updateSettings(
      () => _settings.checks = {..._settings.checks, what: now}..remove(PreventionPolicy.snoozeKey(what)),
    );
  }

  /// Lời nhắc đến hạn ([PreventionPolicy.password] hoặc [PreventionPolicy.recovery]), hoặc `null`.
  String? get dueCheck {
    if (phase != Phase.unlocked || noPassword) return null;
    return PreventionPolicy.due(_settings.checks, DateTime.now());
  }

  Future<void> snoozeCheck(String what) => _updateSettings(
        () => _settings.checks = {..._settings.checks, PreventionPolicy.snoozeKey(what): DateTime.now().add(PreventionPolicy.snooze)},
      );

  /// Người dùng tự kiểm tra còn nhớ mật khẩu hoặc còn giữ recovery key. Trả lời báo lỗi, hoặc `null` nếu đúng. Dùng
  /// chung bộ đếm nhập sai với màn mở khóa.
  Future<String?> checkSecret(String what, String input) async {
    final blocked = _guard.blockedMessage();
    if (blocked != null) return blocked;
    final password = what == PreventionPolicy.password;
    if (password ? await verifyPassphrase(input) : await _verifyRecovery(input)) {
      await _guard.reset();
      await _noteChecked(what);
      if (password) _registerResetKey(input);
      return null;
    }
    return await _guard.countFailure() ?? (password ? tr('Mật khẩu không đúng') : tr('Recovery key này không mở được kho. Có thể bạn đã tạo mã mới sau đó.'));
  }

  @visibleForTesting
  set debugChecks(Map<String, DateTime> checks) {
    _settings.checks = checks;
    _notify();
  }
}
