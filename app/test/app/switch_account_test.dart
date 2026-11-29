// Đổi tài khoản từ màn khóa: gỡ kho và cấu hình đồng bộ khỏi máy, giữ nguyên bản đã đồng bộ.
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';

const _pass = 'mat-khau-doi-tai-khoan-123';

void main() {
  late Directory dir, remote;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vk_switch_');
    remote = Directory.systemTemp.createTempSync('vk_switch_remote_');
  });
  tearDown(() {
    dir.deleteSync(recursive: true);
    remote.deleteSync(recursive: true);
  });

  test('kho đang khóa có đồng bộ: đổi tài khoản gỡ kho khỏi máy, không đụng bản đã đồng bộ', () async {
    final c = VaultController();
    addTearDown(c.dispose);
    await c.init(dir: dir);
    await c.createVault(_pass);
    c.confirmRecoverySaved();
    expect(c.hasSyncedCopy, isFalse);
    await c.setFolderSync(remote.path);
    expect(c.hasSyncedCopy, isTrue);
    final synced = remote.listSync(recursive: true).whereType<File>().length;
    expect(synced, greaterThan(0));
    await c.setLockAfter(0);
    await c.lock();

    await c.switchAccount();

    expect(c.phase, Phase.onboarding);
    expect(c.busy, isFalse);
    expect(c.hasSyncedCopy, isFalse);
    expect(c.provider, isNull);
    expect(File('${dir.path}${Platform.pathSeparator}vankey.vkv').existsSync(), isFalse);
    expect(remote.listSync(recursive: true).whereType<File>().length, synced);
  });
}
