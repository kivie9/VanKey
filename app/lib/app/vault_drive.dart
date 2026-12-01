part of 'vault_controller.dart';

/// Đồng bộ qua Google Drive: đăng nhập Google, tạo hoặc mở kho trên Drive.
extension VaultDrive on VaultController {
  // ---- Google Drive ----

  String _driveError(Object e) => switch (e) {
    SyncAuthException() => errorText(e.message),
    SyncNetworkException() => tr('Không kết nối được Google Drive ({p0}).', {
      'p0': errorText(e.message),
    }),
    _ => tr('Lỗi Google Drive: {p0}', {'p0': e}),
  };

  /// Màn đầu: đăng nhập Google rồi xem Drive đã có kho chưa. `hasVault` = true thì phải MỞ kho (cần mật khẩu của kho),
  /// ngược lại thì TẠO kho mới.
  Future<({String? error, bool hasVault})> driveSignIn() async {
    busy = true;
    error = null;
    _notify();
    try {
      final auth = driveAuthFactory();
      final err = await auth.signIn();
      if (err != null) return (error: err, hasVault: false);
      final blob = await DriveSync(auth, base: driveBase).fetch();
      _pendingDriveAuth = auth;
      return (error: null, hasVault: blob != null);
    } on Object catch (e) {
      return (error: _driveError(e), hasVault: false);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> _useDrive(DriveAccountAuth auth) async {
    _driveAuth = auth;
    _pendingDriveAuth = null;
    await _updateSettings(
      () => _syncTarget = DriveTarget(auth.email ?? ''),
    );
    provider = DriveSync(auth, base: driveBase);
    syncStatus = SyncStatus.idle;
  }

  /// Drive chưa có kho: tạo kho mới bằng [password], bật đồng bộ Drive. Sau đó người dùng lưu mã khôi phục rồi vào app.
  Future<String?> driveCreateVault(String password) async {
    final auth = _pendingDriveAuth;
    if (auth == null) return tr('Đăng nhập Google trước.');
    final weak = VaultController.newPasswordError(password);
    if (weak != null) return weak;
    busy = true;
    error = null;
    _notify();
    try {
      // Kiểm tra lại: nếu máy khác vừa tạo kho trên Drive này thì không tạo đè, phải mở kho đó.
      if (await DriveSync(auth, base: driveBase).fetch() != null) {
        _pendingDriveAuth = null;
        return tr(
          'Google Drive này vừa có kho (tạo ở máy khác). Quay lại và đăng nhập Google lại để mở kho đó.',
        );
      }
      final (session, recovery) = await isoCreateCalibrated(password);
      session.payload = const VaultData().toJson();
      _session = session;
      await _writeNow();
      await _useDrive(auth);
      _syncState = const SyncState();
      await _remember();
      pendingRecovery = recovery.formatted;
      return null;
    } on Object catch (e) {
      return tr('Không tạo được kho: {p0}', {'p0': e});
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Drive đã có kho (tạo ở máy khác): mở bằng mật khẩu của kho rồi vào app.
  Future<String?> driveOpenVault(String password) async {
    final auth = _pendingDriveAuth;
    if (auth == null) return tr('Đăng nhập Google trước.');
    busy = true;
    error = null;
    _notify();
    try {
      final blob = await DriveSync(auth, base: driveBase).fetch();
      if (blob == null) return tr('Không thấy kho trên Google Drive.');
      final VaultSession session;
      try {
        session = await isoOpenPassphrase(blob.bytes, password);
      } on AuthenticationFailedException {
        return tr('Sai mật khẩu kho.');
      } on VaultException catch (e) {
        return tr('Không mở được kho: {p0}', {'p0': errorText(e.message)});
      }
      _session = session;
      await VaultStorage.writeAtomic(_file, blob.bytes);
      await _useDrive(auth);
      _syncState = SyncState(
        baseBytes: blob.bytes,
        remoteVersion: blob.version,
      );
      await _saveSyncState();
      data = VaultData.fromJson(session.payload);
      noPassword = false;
      _markVerified();
      phase = Phase.unlocked;
      await _logUnlock(UnlockMethod.signIn);
      _scheduleSync();
      _scheduleNotifications();
      await _remember();
      return null;
    } on Object catch (e) {
      return _driveError(e);
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Cài đặt: bật đồng bộ Google Drive cho kho đang có trên máy. Từ chối nếu Drive đã có một kho KHÁC (khóa khác).
  Future<String?> enableDriveSync() async {
    final s = _session;
    if (s == null) return tr('Mở khóa kho trước.');
    busy = true;
    _notify();
    try {
      final auth = driveAuthFactory();
      final err = await auth.signIn();
      if (err != null) return err;
      final blob = await DriveSync(auth, base: driveBase).fetch();
      if (blob != null) {
        try {
          await s.decryptRemote(blob.bytes);
        } on AuthenticationFailedException {
          await auth.signOut();
          return tr(
            'Google Drive này đã có một kho khác (khóa khác). Để dùng kho đó, cài lại app và chọn đăng nhập Google ở màn đầu.',
          );
        }
      }
      await _useDrive(auth);
      _syncState = const SyncState();
      _notify();
      unawaited(syncNow());
      return null;
    } on Object catch (e) {
      return _driveError(e);
    } finally {
      busy = false;
      _notify();
    }
  }
}
