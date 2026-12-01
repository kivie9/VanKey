// Đổi mật khẩu phải đưa khe khóa mới lên máy chủ ngay: nếu không, máy khác đăng nhập bằng mật khẩu mới sẽ bị hỏi thêm
// mật khẩu cũ để mở kho.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/node_server.dart';

const _user = 'doi.mat.khau';
const _old = 'mat-khau-truoc-khi-doi-123';
const _new = 'mat-khau-sau-khi-doi-456';

Future<VaultController> _device(Directory dir) async {
  dir.createSync(recursive: true);
  final c = VaultController();
  await c.init(dir: dir);
  addTearDown(c.dispose);
  return c;
}

Future<void> _until(bool Function() cond, String what) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('quá thời gian chờ: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';
  const timeout = Timeout(Duration(minutes: 3));

  Future<(NodeServer, VaultController, Directory)> setUpAccount() async {
    final server = await NodeServer.start();
    addTearDown(server.stop);
    final tmp = Directory.systemTemp.createTempSync('vk_pw_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on Object {
        // Windows có thể còn giữ file một lúc.
      }
    });
    final a = await _device(Directory('${tmp.path}${Platform.pathSeparator}a'));
    expect(await a.signUpWithServer(url: server.url, username: _user, password: _old), isNull);
    a.confirmRecoverySaved();
    a.upsert(Item.create(type: ItemType.note, title: 'N', clock: a.clock, values: {'content': '1'}));
    await a.syncNow();
    await _until(() => a.syncStatus == SyncStatus.idle && a.lastSync != null, 'đồng bộ đầu');
    return (server, a, tmp);
  }

  Future<void> otherDeviceSignsIn(NodeServer server, Directory tmp) async {
    final b = await _device(Directory('${tmp.path}${Platform.pathSeparator}b'));
    final r = await b.signInWithServer(url: server.url, username: _user, password: _new);
    expect(r.vaultMismatch, isFalse, reason: 'kho trên máy chủ phải mở được bằng mật khẩu mới');
    expect(r.error, isNull);
    expect(b.data.items.single.title, 'N');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await _until(() => b.syncStatus != SyncStatus.syncing, 'đồng bộ của máy B');
  }

  test('đổi mật khẩu xong, không bấm gì thêm: máy khác đăng nhập bằng mật khẩu mới là mở được kho', skip: skip, timeout: timeout, () async {
    final (server, a, tmp) = await setUpAccount();

    expect(await a.changeVaultPassword(_old, _new), isNull);

    await otherDeviceSignsIn(server, tmp);
  });

  test('tạo mã khôi phục mới: mã mới lên máy chủ ngay, máy khác nhận đúng mã đó', skip: skip, timeout: timeout, () async {
    final (server, a, tmp) = await setUpAccount();

    final key = await a.newRecoveryKey();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await _until(() => a.syncStatus != SyncStatus.syncing, 'đẩy mã mới');

    final b = await _device(Directory('${tmp.path}${Platform.pathSeparator}b'));
    expect((await b.signInWithServer(url: server.url, username: _user, password: _old)).error, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await _until(() => b.syncStatus != SyncStatus.syncing, 'đồng bộ của máy B');
    await b.lock();
    expect(await b.unlockWithRecovery(key), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await _until(() => b.syncStatus != SyncStatus.syncing, 'đồng bộ sau khi mở');
  });

  test('đổi mật khẩu đúng lúc đang đồng bộ: khe khóa mới vẫn lên máy chủ', skip: skip, timeout: timeout, () async {
    final (server, a, tmp) = await setUpAccount();

    final running = a.syncNow();
    expect(await a.changeVaultPassword(_old, _new), isNull);
    await running;

    await otherDeviceSignsIn(server, tmp);
  });
}
