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
    syncError = null;
    serverKeysUntrusted = false;
    resetPending = null;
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
      var found = out.conflicts;
      if (!identical(data, snapshot)) {
        // Người dùng sửa trong lúc đang đồng bộ: gộp ba chiều (gốc = bản lúc bắt đầu) để không ghi đè mất phần vừa sửa.
        editedDuringSync = true;
        final again = mergeVaults(
          local: data,
          remote: out.data,
          base: snapshot,
        );
        merged = again.merged;
        found = [...found, ...again.conflicts];
      }
      data = merged;
      s.payload = data.toJson();
      _syncState = out.state;
      serverKeysUntrusted = out.untrustedSlots;
      resetPending = out.resetPending;
      // Lưu bản thua trước khi ghi kho đã nhận bản thắng: app tắt giữa chừng cũng không mất bản nào.
      await _setConflicts(pendingConflicts(conflicts, found, data));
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
        {'p0': errorText(e.message)},
      );
    } on SyncAuthException catch (e) {
      syncStatus = SyncStatus.error;
      syncError = tr('Cần đăng nhập lại: {p0}', {'p0': errorText(e.message)});
      if (p is CloudflareSync && identical(provider, p)) await _setSessionRejected(true);
    } on AuthenticationFailedException {
      syncStatus = SyncStatus.error;
      syncError = tr(
        'Bản trên nơi đồng bộ dùng khóa khác (đã đổi mật khẩu hoặc xoay khóa ở máy khác). Khóa rồi mở lại bằng mật khẩu mới.',
      );
    } on VaultException catch (e) {
      syncStatus = SyncStatus.error;
      syncError = tr('Không đồng bộ được: {p0}', {'p0': errorText(e.message)});
    } on FileSystemException catch (e) {
      syncStatus = SyncStatus.error;
      syncError = tr('Không đồng bộ được: {p0}', {'p0': e.message});
    } finally {
      // Lỗi lạ nào cũng không được để trạng thái kẹt ở "đang đồng bộ": khi đó mọi lần đồng bộ sau bị bỏ qua.
      if (syncStatus == SyncStatus.syncing) syncStatus = SyncStatus.error;
      _notify();
      if (editedDuringSync) {
        _scheduleSync(); // bản vừa sửa chưa lên nơi đồng bộ: hẹn đồng bộ lại
      }
    }
  }

  /// Ghi đè khe khóa trên máy chủ bằng khe của máy này. Chỉ gọi sau khi người dùng đã xác thực lại và đồng ý:
  /// mật khẩu và mã khôi phục của máy này thành bản có hiệu lực cho mọi thiết bị. Trả lời báo lỗi, hoặc `null`.
  Future<String?> repairServerKeys() async {
    final p = provider;
    final s = _session;
    if (p is! CloudflareSync || s == null) return tr('Chưa đăng nhập tài khoản máy chủ.');
    await _syncRun?.catchError((Object _) {});
    try {
      final info = await p.fetchVault();
      if (info == null || info.vaultId != s.vaultId) return tr('Kho trên máy chủ không khớp với kho trên máy này.');
      await s.outrankSlots(VaultHeader.fromJson(info.header).slotsRev);
      await _writeNow();
      await p.updateHeader(s.serverHeaderJson, info.headerVersion);
    } on SyncConflictException {
      return tr('Kho trên máy chủ vừa thay đổi. Thử lại.');
    } on SyncNetworkException catch (e) {
      return tr('Không kết nối được máy chủ ({p0}).', {'p0': errorText(e.message)});
    } on SyncAuthException catch (e) {
      return errorText(e.message);
    } on CloudflareApiException catch (e) {
      return _apiText(e);
    } on VaultException catch (e) {
      return errorText(e.message);
    }
    serverKeysUntrusted = false;
    _notify();
    await syncNow();
    return null;
  }

  /// Chọn bản cho một mục xung đột.
  void resolveConflictChoice(ItemConflict c, ConflictChoice choice) {
    unawaited(_setConflicts([
      for (final x in conflicts)
        if (!identical(x, c)) x,
    ]));
    // Chọn bản đã thắng nghĩa là giữ cái đang dùng. Không ghi lại bản trong danh sách: mục có thể đã được sửa tiếp.
    if ((choice == ConflictChoice.keepLocal) != c.localWon) {
      upsert(resolveConflict(c, choice, clock: clock));
    }
    _notify();
  }

  /// Đổi danh sách xung đột và ghi xuống đĩa (khi có phiên đang mở).
  Future<void> _setConflicts(List<ItemConflict> next) {
    if (next.isEmpty && conflicts.isEmpty) return Future<void>.value();
    conflicts = next;
    final s = _session;
    return s == null ? Future<void>.value() : _conflictStore.save(s, next);
  }

  /// Đọc lại các xung đột chưa xử lý khi mở kho.
  Future<void> _loadConflicts(VaultSession session) async {
    final saved = await _conflictStore.load(session);
    final next = pendingConflicts(saved, const [], data);
    conflicts = next;
    if (next.length != saved.length) await _conflictStore.save(session, next);
  }
}
