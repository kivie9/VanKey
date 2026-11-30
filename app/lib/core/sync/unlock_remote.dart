import 'dart:typed_data';

/// Một sự kiện mở khóa đã mã hóa.
final class SealedUnlockEvent {
  const SealedUnlockEvent(this.id, this.blob);
  final String id;
  final Uint8List blob;
}

/// Nơi lưu lịch sử mở khóa ở bảng riêng (máy chủ VanKey). Chỉ thấy byte đã mã hóa.
abstract interface class UnlockRemote {
  /// Khớp `MAX_UNLOCK_PUSH` trong `server/src/handler.ts`.
  static const maxPush = 20;

  /// Gửi tối đa [maxPush] sự kiện. Gửi lại id đã có thì máy chủ bỏ qua.
  Future<void> pushUnlockEvents(List<SealedUnlockEvent> events);

  /// Mọi sự kiện máy chủ còn giữ của tài khoản.
  Future<List<SealedUnlockEvent>> fetchUnlockEvents();
}
