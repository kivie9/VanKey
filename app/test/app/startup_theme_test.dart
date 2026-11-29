// Giao diện đã chọn phải có ngay khi đọc xong cài đặt, để khung hình đầu không lóe nền sáng.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('init báo ngay khi đọc xong cài đặt, lúc đó giao diện tối đã được áp dụng', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vk_theme_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}${Platform.pathSeparator}settings.json').writeAsStringSync(jsonEncode({'theme': 'dark'}));
    final c = VaultController();
    addTearDown(c.dispose);
    final seen = <(String, Phase)>[];
    await c.init(dir: dir, onSettingsLoaded: () => seen.add((c.themeMode, c.phase)));
    expect(seen, [('dark', Phase.loading)]);
  });
}
