part of 'vault_controller.dart';

/// Lịch sử mở khóa: ghi lần mở và lần nhập sai, gửi lên và tải về từ máy chủ.
extension VaultUnlockHistory on VaultController {
  UnlockEvent _unlockEvent(String method, {bool ok = true, DateTime? at}) => UnlockEvent(
    id: uuidV4(),
    at: at ?? DateTime.now(),
    deviceId: deviceId,
    deviceName: VaultController._deviceName,
    method: method,
    ok: ok,
  );

  /// Kho vừa mở: ghi lần mở này cùng các lần nhập sai trước đó vào file lịch sử (không ghi lại kho).
  Future<void> _logUnlock(String method) async {
    final failed = _guard.takePending();
    _failedBeforeUnlock = failed.length;
    final store = _unlockStore;
    final session = _session;
    if (store == null || session == null) return;
    final saved = await store.record(session, [
      for (final f in failed) _unlockEvent(f.method, ok: false, at: f.at),
      _unlockEvent(method),
    ]);
    // Chỉ xóa bản giữ tạm của các lần nhập sai sau khi lịch sử đã nằm trong file.
    if (saved && failed.isNotEmpty) await _guard.clearStoredPending();
  }

  /// Gửi các sự kiện chưa gửi. Không gửi được thì giữ lại cho lần đồng bộ sau; không làm hỏng việc đang làm.
  Future<void> _pushUnlockHistory() async {
    final store = _unlockStore;
    final session = _session;
    final remote = provider;
    if (store == null || session == null || remote is! UnlockRemote || !store.hasUnsent) return;
    try {
      await store.push(session, remote as UnlockRemote);
    } on Object {
      // Mất mạng, hết phiên, hoặc máy chủ chưa cập nhật.
    }
  }

  /// Tải lịch sử của mọi thiết bị. Trả lời báo lỗi, hoặc `null`. Không dùng máy chủ thì chỉ có lịch sử máy này.
  Future<String?> refreshUnlockHistory() async {
    final store = _unlockStore;
    final session = _session;
    final remote = provider;
    if (store == null || session == null || remote is! UnlockRemote) return null;
    try {
      await store.refresh(session, remote as UnlockRemote);
      return null;
    } on Object {
      return tr('Không tải được lịch sử từ máy chủ. Đang hiện phần lưu trên máy này.');
    } finally {
      _notify();
    }
  }

  /// Số lần nhập sai trước lần mở vừa rồi. Mỗi lần mở chỉ trả một lần.
  int takeFailedBeforeUnlock() {
    final n = _failedBeforeUnlock;
    _failedBeforeUnlock = 0;
    return n;
  }
}
