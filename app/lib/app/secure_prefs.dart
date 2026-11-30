import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Kho khóa của hệ điều hành (Android Keystore, Windows Credential Manager, Keychain), dùng cho giá trị nhỏ.
///
/// Các hàm ở đây không bao giờ ném lỗi: kho khóa hỏng hoặc bị khóa thì đọc ra `null` và ghi/xóa bị bỏ qua, app vẫn
/// chạy tiếp với giá trị trong bộ nhớ. Chỗ nào cần biết ghi có thành công không thì dùng [writeOrThrow].
final class SecurePrefs {
  const SecurePrefs([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on Object {
      return null;
    }
  }

  /// Ghi; [value] rỗng hoặc `null` thì xóa khóa.
  Future<void> write(String key, String? value) async {
    try {
      if (value == null || value.isEmpty) {
        await _storage.delete(key: key);
      } else {
        await _storage.write(key: key, value: value);
      }
    } on Object {
      // Không ghi được thì vẫn dùng được trong phiên này.
    }
  }

  /// Ghi và để lỗi đi ra ngoài (ví dụ bật mở khóa bằng vân tay: không cất được khóa thì phải báo).
  Future<void> writeOrThrow(String key, String value) => _storage.write(key: key, value: value);

  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on Object {
      // Không xóa được thì lần sau đọc ra giá trị không khớp sẽ tự xử lý lại.
    }
  }

  Future<void> deleteAll(Iterable<String> keys) async {
    for (final k in keys) {
      await delete(k);
    }
  }
}
