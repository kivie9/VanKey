part of 'vault_controller.dart';

/// Đồng bộ: chọn nơi đồng bộ, chạy đồng bộ, gộp khi sửa trong lúc đồng bộ, xử lý xung đột.
extension VaultSync on VaultController {
  // ---- Đồng bộ ----

  void _applySyncConfig() {
    final t = _syncTarget;
    if (t is FolderTarget) {
      provider = FolderSyncProvider(Directory(t.path));
      syncStatus = SyncStatus.idle;
    } else if (t is ServerTarget) {
      provider = null; // được dựng lại ở _restoreCloudflare sau khi đọc phiên từ Keystore
      syncStatus = SyncStatus.idle;
    } else if (t is DriveTarget) {
      // Token Google được lấy lười khi đồng bộ (khôi phục phiên đã đăng nhập, không hiện giao diện).
      _driveAuth = driveAuthFactory();
      provider = DriveSync(_driveAuth!, base: driveBase);
      syncStatus = SyncStatus.idle;
    } else {
      provider = null;
      syncStatus = SyncStatus.off;
    }
  }

  String get syncLabel => switch (_syncTarget) {
    FolderTarget(:final path) => tr('Thư mục: {p0}', {'p0': path}),
    ServerTarget(:final username) => 'Cloudflare: $username',
    DriveTarget(:final account) => 'Google Drive: $account',
    null => tr('Chưa bật'),
  };

  Future<void> _loadSyncState() async {
    final saved = await _syncStateFile.load();
    _syncState = saved.state;
    lastSync = saved.lastSync ?? lastSync;
  }

  Future<void> _saveSyncState() => _syncStateFile.save(_syncState, lastSync: lastSync);

  Future<void> setFolderSync(String path) async {
    await _updateSettings(() => _syncTarget = FolderTarget(path));
    _applySyncConfig();
    _syncState = const SyncState();
    _notify();
    await syncNow();
  }

  Future<void> disableSync() async {
    _syncTimer?.cancel();
    // Chờ lần đồng bộ đang chạy (mạng treo thì thôi) để nó không ghi file sau khi đã tắt.
    await _syncRun?.timeout(Timing.disableSyncWait, onTimeout: () {}).catchError((Object _) {});
    final drive = _driveAuth;
    if (drive != null) {
      _driveAuth = null;
      await drive.signOut();
    }
    _rejectionPrompted = false;
    await _updateSettings(() {
      _syncTarget = null;
      _settings.sessionRejected = false;
    });
    _applySyncConfig();
    _syncState = const SyncState();
    conflicts = [];
    syncError = null;
    await _syncStateFile.delete();
    _notify();
  }

  void _scheduleSync() {
    if (provider == null) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(Timing.syncDebounce, () => unawaited(syncNow()));
  }

  /// Đồng bộ ngay. An toàn khi gọi nhiều lần: lần đang chạy thì bỏ qua.
  Future<void> syncNow() {
    if (syncStatus == SyncStatus.syncing) return Future<void>.value();
    final run = _runSync();
    _syncRun = run;
    return run;
  }

  Future<void> _runSync() async {
    final p = provider;
    final s = _session;
    if (p == null ||
        s == null ||
        phase != Phase.unlocked ||
        syncStatus == SyncStatus.syncing) {
      return;
    }
    syncStatus = SyncStatus.syncing;
    syncError = null;
    _notify();
    final snapshot = data;
    var editedDuringSync = false;
    try {
      // Máy chủ VanKey đồng bộ từng mục; Drive và thư mục vẫn là cả kho một file.
      final out = p is RecordStore
          ? await RecordSyncService(p).sync(session: s, local: snapshot, state: _syncState)
          : await SyncService(p as SyncProvider).sync(session: s, local: snapshot, state: _syncState);
      // Trong lúc chờ, kho đã bị khóa hoặc nơi đồng bộ đã đổi: bỏ kết quả, không ghi đè trạng thái mới.
      if (!identical(provider, p) || !identical(_session, s)) {
        syncStatus = provider == null ? SyncStatus.off : SyncStatus.idle;
        return;
      }
      out.data.observeVersions(clock);
      var merged = out.data;
      if (!identical(data, snapshot)) {
        // Người dùng sửa trong lúc đang đồng bộ: gộp ba chiều (gốc = bản lúc bắt đầu) để không ghi đè mất phần vừa sửa.
        editedDuringSync = true;
        merged = mergeVaults(
          local: data,
          remote: out.data,
          base: snapshot,
        ).merged;
      }
      data = merged;
      s.payload = data.toJson();
      _syncState = out.state;
      conflicts = out.conflicts;
      lastSync = DateTime.now();
      await _writeNow();
      await _saveSyncState();
      await _pushUnlockHistory();
      await _setSessionRejected(false);
      syncStatus = SyncStatus.idle;
    } on SyncNetworkException catch (e) {
      syncStatus = SyncStatus.error;
      syncError = tr(
        'Không kết nối được nơi đồng bộ ({p0}). Dữ liệu trên máy vẫn an toàn, sẽ thử lại sau.',
        {'p0': e.message},
      );
    } on SyncAuthException catch (e) {
      syncStatus = SyncStatus.error;
      syncError = tr('Cần đăng nhập lại: {p0}', {'p0': e.message});
      if (p is CloudflareSync && identical(provider, p)) await _setSessionRejected(true);
    } on AuthenticationFailedException {
      syncStatus = SyncStatus.error;
      syncError = tr(
        'Bản trên nơi đồng bộ dùng khóa khác (đã đổi mật khẩu hoặc xoay khóa ở máy khác). Khóa rồi mở lại bằng mật khẩu mới.',
      );
    } on VaultException catch (e) {
      syncStatus = SyncStatus.error;
      syncError = tr('Không đồng bộ được: {p0}', {'p0': e.message});
    } finally {
      _notify();
      if (editedDuringSync) {
        _scheduleSync(); // bản vừa sửa chưa lên nơi đồng bộ: hẹn đồng bộ lại
      }
    }
  }

  /// Chọn bản cho một mục xung đột.
  void resolveConflictChoice(ItemConflict c, ConflictChoice choice) {
    upsert(resolveConflict(c, choice, clock: clock));
    conflicts = [
      for (final x in conflicts)
        if (x.id != c.id) x,
    ];
    _notify();
  }
}
