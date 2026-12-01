import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'vault_file.dart';

/// Xác thực bộ khe khóa trong header (`docs/technical/vault-format.md`).
///
/// Header trên máy chủ nằm ngoài mọi phép mã hóa, nên người chỉ có access token cũng ghi đè được. `slotsMac` chỉ tạo
/// được khi có vault key: máy nhận khe khóa từ máy chủ phải kiểm tra nó, nếu không một khe hỏng sẽ làm kho trên máy
/// không mở lại được bằng mật khẩu đúng.
abstract final class SlotsMac {
  /// Trường trong header.
  static const field = 'slotsMac';

  /// Đánh dấu cục bộ: kho mở từ header máy chủ không có MAC, nên chưa được tự ký các khe đó (xem
  /// [VaultSession.openHeaderWithPassphrase]). Không gửi lên máy chủ.
  static const unverifiedField = 'slotsUnverified';

  /// Nhãn HKDF của khóa MAC.
  static const info = 'vankey/slots-mac/v1';

  static Object? _sorted(Object? v) {
    if (v is Map) {
      final keys = [for (final k in v.keys) k as String]..sort();
      return {for (final k in keys) k: _sorted(v[k])};
    }
    if (v is List) return [for (final e in v) _sorted(e)];
    return v;
  }

  /// Dạng chuẩn của mọi khe (kể cả loại chưa biết): JSON không khoảng trắng, khóa đã sắp, khe sắp theo `type` rồi `id`.
  static String canonical(VaultHeader header) {
    final slots = [for (final s in header.slots) s.toJson(), ...header.unknownSlots];
    String order(Map<String, dynamic> s) => '${s['type']}\u0000${s['id']}\u0000${jsonEncode(_sorted(s))}';
    slots.sort((a, b) => order(a).compareTo(order(b)));
    return jsonEncode(_sorted(slots));
  }

  static Future<String> compute(Uint8List macKey, VaultHeader header) async {
    final message = utf8.encode('vankey/slots/v1|${header.vaultId}|${header.slotsRev}|${canonical(header)}');
    final mac = await Hmac.sha256().calculateMac(message, secretKey: SecretKey(macKey));
    return base64.encode(mac.bytes);
  }

  /// So sánh trong thời gian không phụ thuộc nội dung.
  static bool equal(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

enum SlotsTrust { valid, missing, invalid }

/// Kết quả khi đối chiếu khe khóa của máy này với bản trên nơi đồng bộ.
enum SlotsSync {
  /// Không phải làm gì.
  unchanged,

  /// Đã nhận khe khóa (hoặc phiên bản, MAC) của bản từ xa.
  adopted,

  /// Bản của máy này mới hơn hoặc dùng để sửa bản từ xa: cần đẩy header lên.
  push,

  /// Bản từ xa khác và không xác thực được: không nhận, không tự ghi đè, báo người dùng.
  untrusted,
}
