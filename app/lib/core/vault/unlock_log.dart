/// Lịch sử mở khóa. **Không nằm trong dữ liệu kho**: máy giữ trong một file riêng, máy chủ giữ ở bảng riêng
/// (`docs/technical/sync.md`). Cả hai đều mã hóa bằng khóa dẫn xuất từ vault key.
library;

/// Cách mở (hoặc thử mở) kho.
abstract final class UnlockMethod {
  static const password = 'password';
  static const recovery = 'recovery';
  static const biometric = 'biometric';

  /// App tự mở bằng khóa đã ghi nhớ (chế độ "Không tự khóa").
  static const remembered = 'remembered';

  /// Đặt lại mật khẩu bằng recovery key qua máy chủ.
  static const recoveryReset = 'recoveryReset';

  /// Đăng nhập trên máy mới rồi tải kho về.
  static const signIn = 'signIn';

  /// Nhập sai khi app hỏi lại mật khẩu trước một thao tác nhạy cảm.
  static const reauth = 'reauth';
}

/// Một lần mở khóa, thành công hoặc nhập sai.
final class UnlockEvent {
  UnlockEvent({
    required this.id,
    required DateTime at,
    required this.deviceId,
    required this.deviceName,
    required this.method,
    this.ok = true,
  }) : at = at.toUtc();

  /// Id ngẫu nhiên, do máy ghi sự kiện sinh ra: gửi lại hay tải về nhiều lần không tạo dòng trùng.
  final String id;
  final DateTime at;
  final String deviceId;
  final String deviceName;
  final String method;
  final bool ok;

  /// Nội dung được mã hóa. [id] nằm ngoài (gắn vào bản mã qua AAD).
  Map<String, dynamic> toJson() => {
        'at': at.toIso8601String(),
        'device': deviceId,
        'name': deviceName,
        'method': method,
        'ok': ok,
      };

  /// `null` nếu thiếu thời điểm hoặc thiết bị.
  static UnlockEvent? fromJson(String id, Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final at = j['at'] is String ? DateTime.tryParse(j['at'] as String) : null;
    final device = j['device'];
    if (at == null || device is! String) return null;
    return UnlockEvent(
      id: id,
      at: at,
      deviceId: device,
      deviceName: j['name'] is String ? j['name'] as String : '',
      method: j['method'] is String ? j['method'] as String : '',
      ok: j['ok'] != false,
    );
  }
}

/// Các sự kiện máy này đang giữ, kèm id những sự kiện chưa gửi được lên máy chủ. Bất biến.
final class UnlockHistory {
  const UnlockHistory([this.events = const [], this.unsent = const {}]);

  /// Số dòng giữ lại. Khớp `MAX_UNLOCK_EVENTS` trong `server/src/handler.ts`.
  static const maxEvents = 500;

  /// Mới nhất trước.
  final List<UnlockEvent> events;
  final Set<String> unsent;

  static UnlockHistory _of(Iterable<UnlockEvent> events, Set<String> unsent) {
    final byId = {for (final e in events) e.id: e};
    final sorted = byId.values.toList()
      ..sort((a, b) {
        final t = b.at.compareTo(a.at);
        return t != 0 ? t : b.id.compareTo(a.id);
      });
    final kept = sorted.length > maxEvents ? sorted.sublist(0, maxEvents) : sorted;
    final ids = {for (final e in kept) e.id};
    return UnlockHistory(List.unmodifiable(kept), Set.unmodifiable(unsent.where(ids.contains)));
  }

  /// Thêm sự kiện mới của máy này: còn phải gửi.
  UnlockHistory record(Iterable<UnlockEvent> added) =>
      _of([...events, ...added], {...unsent, for (final e in added) e.id});

  /// Đánh dấu mọi sự kiện đang giữ là chưa gửi (nối với máy chủ có thể không còn lịch sử cũ).
  UnlockHistory resend() => _of(events, {for (final e in events) e.id});

  /// Gộp sự kiện tải từ máy chủ.
  UnlockHistory addRemote(Iterable<UnlockEvent> remote) => _of([...events, ...remote], unsent);

  UnlockHistory markSent(Iterable<String> ids) => _of(events, unsent.difference(ids.toSet()));

  Map<String, dynamic> toJson() => {
        'events': [
          for (final e in events) {'id': e.id, ...e.toJson()},
        ],
        'unsent': unsent.toList(),
      };

  factory UnlockHistory.fromJson(Map<String, dynamic> j) => _of(
        [
          for (final e in (j['events'] as List?) ?? const [])
            if (e is Map<String, dynamic> && e['id'] is String) ?UnlockEvent.fromJson(e['id'] as String, e),
        ],
        {for (final id in (j['unsent'] as List?) ?? const []) if (id is String) id},
      );
}
