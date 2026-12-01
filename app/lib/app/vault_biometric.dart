part of 'vault_controller.dart';

/// Mở khóa và xác thực lại bằng vân tay hoặc Windows Hello.
extension VaultBiometric on VaultController {
  // ---- Vân tay ----
  //
  // Android: vault key được mã hóa bằng khóa AES trong Keystore, chỉ dùng được sau khi BiometricPrompt xác thực
  // (BiometricVault.kt). Không cất mật khẩu; vá app hay root máy cũng không lấy được vault key nếu không có vân tay.
  // Windows: tương tự, vault key được mã hóa bằng khóa suy ra từ chữ ký của khóa Windows Hello (nằm trong TPM), chỉ ký
  // được sau khi người dùng xác thực bằng khuôn mặt, vân tay hoặc PIN (hello_vault.cpp).
  // Nền tảng khác (iOS, macOS): chưa gắn được với khóa, vẫn cất mật khẩu trong kho khóa của hệ điều hành và dùng xác
  // thực sinh trắc như một lớp chặn của app.

  bool get _bioBound => PlatformBridge.bioBound;

  Future<String?> _readBio() => _readStored(_bioBound ? VaultController._bioBlobKey : VaultController._bioKey);

  /// Bản trước trên Android cất mật khẩu dạng đọc được (chỉ chặn bằng giao diện): xóa ngay, người dùng bật lại.
  Future<void> _dropLegacyBio() async {
    if (!_bioBound || await _readStored(VaultController._bioKey) == null) return;
    await VaultController._secure.delete(VaultController._bioKey);
    bioNeedsReenable = true;
  }

  Future<bool> biometricAvailable() async {
    if (_bioBound) return PlatformBridge.bioAvailable();
    try {
      return await _localAuth.canCheckBiometrics &&
          await _localAuth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  /// Bật mở khóa bằng vân tay: xác minh mật khẩu hiện tại rồi cất (Android: vault key đã bọc bằng khóa Keystore).
  Future<String?> enableBiometric(String passphrase) async {
    final bytes = await VaultStorage.read(_file);
    if (bytes == null) return tr('Không thấy file kho');
    final VaultSession probe;
    try {
      probe = await isoOpenPassphrase(bytes, passphrase);
    } on AuthenticationFailedException {
      return tr('Mật khẩu không đúng');
    }
    try {
      if (_bioBound) {
        final key = probe.exportKey();
        try {
          final blob = await external(
            () => PlatformBridge.bioEncrypt(
              key,
              title: tr('Xác nhận để bật mở khóa bằng vân tay'),
              cancel: tr('Hủy'),
            ),
          );
          await VaultController._secure.writeOrThrow(VaultController._bioBlobKey, base64Encode(blob));
        } finally {
          key.fillRange(0, key.length, 0);
        }
      } else {
        final ok = await external(
          () => _localAuth.authenticate(
            localizedReason: tr('Xác nhận để bật mở khóa bằng vân tay'),
            biometricOnly: true,
          ),
        );
        if (!ok) {
          return tr('Chưa xác thực được bằng {p0}', {
            'p0': VaultController.bioName,
          });
        }
        await VaultController._secure.writeOrThrow(VaultController._bioKey, passphrase);
      }
    } on BioException catch (e) {
      return e.code == 'canceled'
          ? tr('Chưa xác thực được bằng {p0}', {'p0': VaultController.bioName})
          : tr('Không bật được: {p0}', {'p0': e.message ?? e.code});
    } on Object catch (e) {
      return tr('Không bật được: {p0}', {'p0': e});
    } finally {
      probe.close();
    }
    biometricEnabled = true;
    bioNeedsReenable = false;
    _notify();
    return null;
  }

  /// Bật mở khóa bằng sinh trắc từ kho đang mở, không cần mật khẩu: để thiết bị còn mở lại được kho trong lúc chờ đặt
  /// lại mật khẩu. Chỉ làm được khi khóa gắn với phần cứng (Android, Windows), vì nơi khác phải cất mật khẩu.
  /// `true` nếu sinh trắc đã bật.
  Future<bool> enableBiometricFromSession() async {
    if (biometricEnabled) return true;
    final s = _session;
    if (s == null || !_bioBound || !await biometricAvailable()) return false;
    final key = s.exportKey();
    try {
      final blob = await external(
        () => PlatformBridge.bioEncrypt(key, title: tr('Xác nhận để bật mở khóa bằng vân tay'), cancel: tr('Hủy')),
      );
      await VaultController._secure.writeOrThrow(VaultController._bioBlobKey, base64Encode(blob));
    } on Object {
      return false;
    } finally {
      key.fillRange(0, key.length, 0);
    }
    biometricEnabled = true;
    bioNeedsReenable = false;
    _notify();
    return true;
  }

  Future<void> disableBiometric() async {
    await VaultController._secure.deleteAll([VaultController._bioKey, VaultController._bioBlobKey]);
    await PlatformBridge.bioDelete();
    biometricEnabled = false;
    _notify();
  }

  Future<bool> unlockWithBiometric() async {
    final stored = await _readBio();
    if (stored == null) return false;
    if (!_bioBound) {
      try {
        final ok = await external(
          () => _localAuth.authenticate(
            localizedReason: tr('Mở khóa VanKey'),
            biometricOnly: true,
          ),
        );
        if (!ok) return false;
      } on Object {
        return false;
      }
      final opened = await _unlock(
        (b) => isoOpenPassphrase(b, stored),
        method: UnlockMethod.biometric,
        trackFailures: false,
      );
      if (!opened) await disableBiometric(); // mật khẩu đã đổi: bỏ vân tay cũ
      if (opened) _markVerified();
      if (opened) await _remember();
      return opened;
    }
    final Uint8List key;
    try {
      final blob = base64Decode(stored);
      key = await external(
        () => PlatformBridge.bioDecrypt(
          blob,
          title: tr('Mở khóa VanKey'),
          cancel: tr('Dùng mật khẩu'),
        ),
      );
    } on BioException catch (e) {
      if (e.code == 'invalidated' || e.code == 'corrupt') {
        await disableBiometric();
        error = tr(
          'Khóa {p0} trên máy đã thay đổi. Nhập mật khẩu rồi bật lại mở khóa bằng {p0}.',
          {'p0': VaultController.bioName},
        );
        _notify();
      }
      return false;
    } on FormatException {
      await disableBiometric();
      return false;
    }
    final opened = await _unlock(
      (b) => isoOpenKey(b, key),
      method: UnlockMethod.biometric,
      trackFailures: false,
    );
    key.fillRange(0, key.length, 0);
    if (!opened) {
      await disableBiometric(); // kho đã xoay khóa ở máy khác: bỏ vân tay cũ
    }
    if (opened) _markVerified();
    if (opened) await _remember();
    return opened;
  }
}
