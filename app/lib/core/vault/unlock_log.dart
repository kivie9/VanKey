import 'models.dart';

/// Lịch sử mở khóa, nằm **trong dữ liệu kho** (`VaultData.extra`, khóa [key]) nên được mã hóa và đồng bộ như mọi
/// thứ khác trong kho (đồng bộ theo từng mục: bản ghi `meta`). Bản app cũ và bản web giữ nguyên hoặc bỏ qua trường
/// lạ này nên không bị ảnh hưởng.
///
/// Gộp là **hợp** của hai danh sách: không có xung đột, thứ tự gộp không đổi kết quả, và mục bị một bản cũ ghi đè
/// mất trên nơi đồng bộ sẽ được máy còn giữ nó gửi lại.
abstract final class UnlockLog {
  static const key = 'unlockLog';

  /// Số dòng giữ lại cho mỗi thiết bị, và số thiết bị tối đa (bỏ thiết bị lâu không dùng nhất).
  static const maxPerDevice = 50;
  static const maxDevices = 20;

  /// Các dòng, mới nhất trước.
  static List<UnlockEvent> read(VaultData d) =>
      [for (final e in _entries(d.extra[key]).reversed) UnlockEvent._(e)];

  static VaultData add(VaultData d, Iterable<UnlockEvent> events) {
    if (events.isEmpty) return d;
    return d.copyWith(extra: {...d.extra, key: merge(d.extra[key], [for (final e in events) e._json])});
  }

  /// Hợp hai danh sách thô: bỏ trùng, xếp từ cũ đến mới, cắt theo [maxPerDevice] và [maxDevices].
  static List<Map<String, dynamic>> merge(Object? a, Object? b) {
    final seen = <String, Map<String, dynamic>>{};
    for (final e in [..._entries(a), ..._entries(b)]) {
      seen[_id(e)] = e;
    }
    final newestFirst = seen.values.toList()..sort((x, y) => _compare(y, x));
    final perDevice = <String, int>{};
    final kept = <Map<String, dynamic>>[];
    for (final e in newestFirst) {
      final device = e['device'] as String;
      if (!perDevice.containsKey(device) && perDevice.length >= maxDevices) continue;
      final n = perDevice[device] ?? 0;
      if (n >= maxPerDevice) continue;
      perDevice[device] = n + 1;
      kept.add(e);
    }
    return kept.reversed.toList();
  }

  /// Chỉ lấy dòng đọc được (có thời điểm và thiết bị).
  static List<Map<String, dynamic>> _entries(Object? raw) => [
        if (raw is List)
          for (final e in raw)
            if (e is Map<String, dynamic> && e['at'] is String && e['device'] is String) e,
      ];

  static String _id(Map<String, dynamic> e) => '${e['at']}|${e['device']}|${e['method']}|${e['ok']}';

  // `at` luôn là ISO 8601 UTC đủ micro giây do [UnlockEvent] ghi, nên so chuỗi là so thời gian.
  static int _compare(Map<String, dynamic> a, Map<String, dynamic> b) {
    final t = (a['at'] as String).compareTo(b['at'] as String);
    return t != 0 ? t : _id(a).compareTo(_id(b));
  }
}

/// Cách mở (hoặc thử mở) kho.
abstract final class UnlockMethod {
  static const password = 'password';
  static const recovery = 'recovery';
  static const biometric = 'biometric';

  /// App tự mở bằng khóa đã ghi nhớ (chế độ "Không tự khóa").
  static const remembered = 'remembered';

  /// Đăng nhập trên máy mới rồi tải kho về.
  static const signIn = 'signIn';

  /// Nhập sai khi app hỏi lại mật khẩu trước một thao tác nhạy cảm.
  static const reauth = 'reauth';
}

/// Một lần mở khóa, thành công hoặc nhập sai.
final class UnlockEvent {
  UnlockEvent({required DateTime at, required String deviceId, required String deviceName, required String method, bool ok = true})
      : _json = {'at': _stamp(at), 'device': deviceId, 'name': deviceName, 'method': method, 'ok': ok};

  UnlockEvent._(this._json);

  final Map<String, dynamic> _json;

  /// Luôn ghi đủ 6 chữ số phần lẻ để so chuỗi đúng thứ tự thời gian.
  static String _stamp(DateTime t) {
    final u = t.toUtc();
    final s = DateTime.utc(u.year, u.month, u.day, u.hour, u.minute, u.second).toIso8601String();
    final micros = (u.millisecond * 1000 + u.microsecond).toString().padLeft(6, '0');
    return '${s.substring(0, 19)}.${micros}Z';
  }

  DateTime get at => DateTime.tryParse(_json['at'] as String)?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  String get deviceId => _json['device'] as String;
  String get deviceName => _json['name'] is String ? _json['name'] as String : '';
  String get method => _json['method'] is String ? _json['method'] as String : '';
  bool get ok => _json['ok'] != false;
}
