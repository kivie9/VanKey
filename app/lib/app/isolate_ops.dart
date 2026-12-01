import 'dart:isolate';
import 'dart:typed_data';

import '../core/crypto/calibrate.dart';
import '../core/crypto/kdf.dart';
import '../core/crypto/recovery_key.dart';
import '../core/errors.dart';
import '../core/sync/cloudflare_sync.dart';
import '../core/vault/vault_session.dart';

// Các phép tính nặng (Argon2id, ~1 giây) chạy trong isolate riêng để giao diện không đứng.
//
// QUAN TRỌNG: mỗi hàm ở đây là hàm cấp cao nhất và chỉ truyền giá trị đơn giản vào isolate. Nếu để lệnh
// `Isolate.run` nằm trong một phương thức của lớp có trạng thái (VaultController), closure có thể vô tình
// kéo theo cả `this` (gồm Timer, luồng...) và Dart sẽ báo "object is unsendable". Lỗi này đã bắt được bằng test đầu cuối.

Future<(VaultSession, RecoveryKey)> isoCreateCalibrated(String passphrase) => Isolate.run(() async {
      final params = await Argon2Calibration.calibrate();
      return VaultSession.create(passphrase: passphrase, params: params);
    });

Future<(VaultSession, RecoveryKey)> isoCreateWith(String passphrase, Argon2Params params) =>
    Isolate.run(() => VaultSession.create(passphrase: passphrase, params: params));

Future<VaultSession> isoOpenPassphrase(Uint8List bytes, String passphrase) =>
    Isolate.run(() => VaultSession.openWithPassphrase(bytes, passphrase));

Future<VaultSession> isoOpenKey(Uint8List bytes, Uint8List key) =>
    Isolate.run(() => VaultSession.openWithKey(bytes, key));

Future<VaultSession> isoOpenRecovery(Uint8List bytes, RecoveryKey key) =>
    Isolate.run(() => VaultSession.openWithRecoveryKey(bytes, key));

/// Mở kho từ header tải về từ máy chủ (dữ liệu còn trống, lấy bằng đồng bộ).
Future<VaultSession> isoOpenHeaderPassphrase(Map<String, dynamic> header, String passphrase) =>
    Isolate.run(() => VaultSession.openHeaderWithPassphrase(header, passphrase));

Future<VaultSession> isoOpenHeaderRecovery(Map<String, dynamic> header, RecoveryKey key) =>
    Isolate.run(() => VaultSession.openHeaderWithRecoveryKey(header, key));

/// Đặt passphrase mới cho phiên (trả về bản phiên đã cập nhật; phiên cũ nên đóng).
Future<VaultSession> isoRewrap(VaultSession session, String passphrase, Argon2Params params) => Isolate.run(() async {
      await session.changePassphrase(passphrase, params: params);
      return session;
    });

/// Bản sao của phiên mang mã khôi phục mới; phiên gốc không đổi cho tới khi người gọi nhận bản sao.
Future<(VaultSession, RecoveryKey)> isoWithNewRecovery(VaultSession session, [RecoveryKey? use]) => Isolate.run(() async {
      final key = await session.regenerateRecoveryKey(use);
      return (session, key);
    });

Future<String> isoAuthKey(String username, String password) => Isolate.run(() => CloudflareApi.deriveAuthKey(username, password));

Future<String> isoLegacyAuthKey(String username, String password) => Isolate.run(() => CloudflareApi.deriveLegacyAuthKey(username, password));

/// Mở một file sao lưu bằng mật khẩu kho hoặc mã khôi phục (của lúc tạo file) và trả về dữ liệu bên trong.
/// Không khớp cả hai → [AuthenticationFailedException]. Vault key của file bị xóa ngay trong isolate.
Future<Map<String, dynamic>> isoReadBackup(Uint8List bytes, String secret) => Isolate.run(() async {
      VaultSession session;
      try {
        session = await VaultSession.openWithPassphrase(bytes, secret);
      } on AuthenticationFailedException {
        final RecoveryKey key;
        try {
          key = RecoveryKey.parse(secret);
        } on InvalidInputException {
          throw const AuthenticationFailedException();
        }
        session = await VaultSession.openWithRecoveryKey(bytes, key);
      }
      final payload = session.payload;
      session.close();
      return payload;
    });
