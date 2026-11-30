// Ghi file kho và file cài đặt: một lần ghi hỏng không được làm các lần sau bị bỏ qua; ghi dồn dập không làm hỏng file.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/constants.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/vault_session.dart';
import 'package:vankey/core/vault/vault_storage.dart';

const _pass = 'mat-khau-ghi-file-123';

Future<VaultController> _open(Directory dir) async {
  final c = VaultController();
  await c.init(dir: dir);
  addTearDown(c.dispose);
  return c;
}

void main() {
  late Directory dir;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vk_save_');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('một lần ghi kho thất bại không chặn các lần ghi sau', () async {
    final c = await _open(dir);
    await c.createVault(_pass);
    c.confirmRecoverySaved();
    await c.backupBytes(); // ghi xong lần đầu

    // Chặn đường ghi: file tạm không tạo được vì đã có thư mục cùng tên.
    final blocker = Directory('${dir.path}${Platform.pathSeparator}vankey.vkv.tmp')..createSync();
    c.upsert(Item.create(type: ItemType.login, title: 'trong lúc đĩa lỗi', clock: c.clock));
    await expectLater(c.backupBytes(), throwsA(isA<FileSystemException>()));
    blocker.deleteSync();

    c.upsert(Item.create(type: ItemType.login, title: 'sau khi hết lỗi', clock: c.clock));
    final saved = await VaultSession.openWithPassphrase(await c.backupBytes(), _pass);
    expect(VaultData.fromJson(saved.payload).items.map((i) => i.title), containsAll(['trong lúc đĩa lỗi', 'sau khi hết lỗi']));
    await c.lock();
  });

  test('đổi nhiều cài đặt cùng lúc: file cài đặt vẫn đọc được và mang giá trị cuối', () async {
    final c = await _open(dir);
    await Future.wait([
      for (var i = 0; i < 20; i++) c.setTagColor('thẻ số $i có tên khá dài để file thay đổi độ dài', null),
      c.setAccent(3),
      c.setTheme('dark'),
      c.setLanguage('en'),
      c.setAccent(2),
    ]);
    final file = File('${dir.path}${Platform.pathSeparator}${Storage.settingsFile}');
    final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect((j[SettingsKey.accent], j[SettingsKey.theme], j[SettingsKey.language]), (2, 'dark', 'en'));
    expect(await VaultStorage.read(File('${file.path}.tmp')), isNull);
  });
}
