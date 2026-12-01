// Xung đột chưa xử lý phải còn đó tới khi người dùng chọn: qua lần đồng bộ sau, qua khóa app và khởi động lại.
// Bản thua chỉ còn ở danh sách này, nên mất danh sách là mất dữ liệu.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/merge.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/node_server.dart';

const _user = 'xung.dot';
const _pass = 'mat-khau-xung-dot-123';
const _loser = 'noi-dung-sua-tren-may-B';
const _winner = 'noi-dung-sua-tren-may-A';

Future<VaultController> _device(Directory dir) async {
  dir.createSync(recursive: true);
  final c = VaultController();
  await c.init(dir: dir);
  addTearDown(c.dispose);
  return c;
}

Future<void> _until(bool Function() cond) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('quá thời gian chờ');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Chờ lần đồng bộ tự chạy sau khi mở khóa kết thúc, để nó không chạy tiếp khi test đã dọn controller.
Future<void> _idle(VaultController c) async {
  await Future<void>.delayed(const Duration(milliseconds: 200));
  await _until(() => c.syncStatus != SyncStatus.syncing);
}

Future<void> _sync(VaultController c) async {
  await _until(() => c.syncStatus != SyncStatus.syncing);
  await c.syncNow();
  await _until(() => c.syncStatus != SyncStatus.syncing);
  expect(c.syncError, isNull);
}

String _text(VaultController c) => c.data.items.single.valueOf('content')!;

void _edit(VaultController c, String text) {
  final i = c.data.items.single;
  c.upsert(i.edit(clock: c.clock, fields: [for (final f in i.fields) f.key == 'content' ? f.copyWith(value: text) : f]));
}

/// A và B cùng sửa một ghi chú; B sửa trước nên thua. Trả về hai máy sau khi B đã đồng bộ và thấy xung đột.
Future<(VaultController, VaultController, Directory)> _conflict() async {
  final server = await NodeServer.start();
  addTearDown(server.stop);
  final tmp = Directory.systemTemp.createTempSync('vk_conflict_');
  addTearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      // Windows có thể còn giữ file một lúc.
    }
  });
  final a = await _device(Directory('${tmp.path}${Platform.pathSeparator}a'));
  expect(await a.signUpWithServer(url: server.url, username: _user, password: _pass), isNull);
  a.confirmRecoverySaved();
  a.upsert(Item.create(type: ItemType.note, title: 'Ghi chú', clock: a.clock, values: {'content': 'ban-dau'}));
  await _sync(a);
  final bDir = Directory('${tmp.path}${Platform.pathSeparator}b');
  final b = await _device(bDir);
  expect((await b.signInWithServer(url: server.url, username: _user, password: _pass)).error, isNull);
  await _sync(b);

  _edit(b, _loser);
  await Future<void>.delayed(const Duration(milliseconds: 20));
  _edit(a, _winner);
  await _sync(a);
  await _sync(b);
  expect(_text(b), _winner);
  expect(b.conflicts.single.local.valueOf('content'), _loser);
  return (a, b, bDir);
}

File _stored(Directory dir) => File('${dir.path}${Platform.pathSeparator}conflicts.bin');

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';
  const timeout = Timeout(Duration(minutes: 3));

  test('xung đột còn sau lần đồng bộ sau, khóa app và khởi động lại; file lưu được mã hóa', skip: skip, timeout: timeout, () async {
    final (_, b, bDir) = await _conflict();

    await _sync(b);
    await _sync(b);
    expect(b.conflicts.single.local.valueOf('content'), _loser, reason: 'đồng bộ thêm không được xóa xung đột');

    final bytes = _stored(bDir).readAsBytesSync();
    expect(latin1.decode(bytes).contains(_loser), isFalse, reason: 'không lưu dạng đọc được');

    await b.lock();
    expect(b.conflicts, isEmpty, reason: 'khóa kho thì không giữ bí mật trong bộ nhớ');
    expect(await b.unlockWithPassphrase(_pass), isTrue);
    expect(b.conflicts.single.local.valueOf('content'), _loser);
    await _sync(b);

    await b.lock();
    final restarted = await _device(bDir);
    expect(await restarted.unlockWithPassphrase(_pass), isTrue);
    expect(restarted.conflicts.single.local.valueOf('content'), _loser);
    await _idle(restarted);
  });

  test('chọn bản thua: lấy lại được nội dung, máy kia nhận theo, xung đột và file lưu biến mất', skip: skip, timeout: timeout, () async {
    final (a, b, bDir) = await _conflict();
    await _sync(b);

    b.resolveConflictChoice(b.conflicts.single, ConflictChoice.keepLocal);
    expect(_text(b), _loser);
    expect(b.conflicts, isEmpty);
    await _sync(b);
    await _sync(a);
    expect(_text(a), _loser);
    await _until(() => !_stored(bDir).existsSync());
    await b.lock();
    expect(await b.unlockWithPassphrase(_pass), isTrue);
    expect(b.conflicts, isEmpty);
    await _idle(b);
  });

  test('chọn bản đang dùng sau khi đã sửa tiếp: giữ bản sửa mới, không quay về bản cũ', skip: skip, timeout: timeout, () async {
    final (_, b, _) = await _conflict();
    _edit(b, 'sua-tiep-sau-xung-dot');
    final c = b.conflicts.single;

    b.resolveConflictChoice(c, ConflictChoice.keepRemote);
    expect(_text(b), 'sua-tiep-sau-xung-dot');
    expect(b.conflicts, isEmpty);
  });

  test('xóa vĩnh viễn mục thì bỏ luôn bản xung đột của nó', skip: skip, timeout: timeout, () async {
    final (_, b, bDir) = await _conflict();

    b.purge(b.data.items.single);
    expect(b.conflicts, isEmpty);
    await _until(() => !_stored(bDir).existsSync());
  });

  test('xung đột lần hai trên cùng mục không làm mất bản thua của lần đầu', skip: skip, timeout: timeout, () async {
    final (a, b, _) = await _conflict();

    _edit(b, 'b-lan-hai');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await _sync(a);
    _edit(a, 'a-lan-hai');
    await _sync(a);
    await _sync(b);

    expect([for (final c in b.conflicts) c.local.valueOf('content')], containsAll([_loser, 'b-lan-hai']));
  });
}
