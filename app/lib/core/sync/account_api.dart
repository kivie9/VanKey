/// Kiểu dữ liệu của phần khôi phục khi quên mật khẩu và đặt lại từ thiết bị còn kho (máy chủ: `server/src/handler.ts`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../crypto/kdf.dart';
import '../crypto/recovery_key.dart';

/// Mã gửi máy chủ để chứng minh đang giữ một bí mật, mà không gửi chính bí mật đó.
abstract final class AccountKeys {
  static const recoveryInfo = 'vankey/recovery-auth/v1';
  static const resetInfo = 'vankey/vault-reset/v1';
  static const recoverySaltLabel = 'vankey-recovery-auth-v1';
  static const resetSaltLabel = 'vankey-vault-reset-auth-v1';

  static Uint8List salt(String label, String username) =>
      Uint8List.fromList(sha256.convert(utf8.encode('$label|${username.trim().toLowerCase()}')).bytes.sublist(0, Kdf.saltLength));

  static Future<String> derive(Uint8List secret, {required String saltLabel, required String info, required String username}) async =>
      base64.encode(await const Kdf().hkdfSha256(ikm: secret, salt: salt(saltLabel, username), info: Uint8List.fromList(utf8.encode(info))));

  /// Mã kiểm tra dẫn xuất từ recovery key. Nhãn khác nhãn của khóa bọc kho nên không suy ra được khóa mở khe. Recovery
  /// key có 120 bit ngẫu nhiên nên không cần Argon2.
  static Future<String> recoveryAuthKey(String username, RecoveryKey key) =>
      derive(key.bytes, saltLabel: recoverySaltLabel, info: recoveryInfo, username: username);
}

/// Yêu cầu đặt lại mật khẩu đang chờ của tài khoản.
final class ResetPending {
  const ResetPending({required this.own, required this.deviceName, required this.readyAt, required this.expiresAt});

  /// Do chính thiết bị này gửi.
  final bool own;
  final String deviceName;
  final DateTime readyAt;
  final DateTime expiresAt;

  bool readyBy(DateTime now) => !now.isBefore(readyAt);

  static DateTime time(Object? seconds) => DateTime.fromMillisecondsSinceEpoch((seconds as num).toInt() * 1000);

  /// `null` nếu máy chủ không báo yêu cầu nào (hoặc máy chủ bản cũ).
  static ResetPending? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final ready = j['readyAt'], expires = j['expiresAt'];
    if (ready is! num || expires is! num) return null;
    return ResetPending(
      own: j['own'] == true,
      deviceName: j['deviceName'] is String ? j['deviceName'] as String : '',
      readyAt: time(ready),
      expiresAt: time(expires),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ResetPending && other.own == own && other.deviceName == deviceName && other.readyAt == readyAt && other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(own, deviceName, readyAt, expiresAt);
}

/// Trạng thái đặt lại từ thiết bị còn kho của tài khoản.
final class ResetStatus {
  const ResetStatus({required this.registered, required this.off, this.pending});
  final bool registered;

  /// Người dùng đã tắt: app không tự đăng ký lại.
  final bool off;
  final ResetPending? pending;
}

/// Phản hồi của bước đầu khi khôi phục bằng recovery key.
final class RecoveryBegin {
  const RecoveryBegin({required this.header, required this.headerVersion});
  final Map<String, dynamic> header;
  final int headerVersion;
}
