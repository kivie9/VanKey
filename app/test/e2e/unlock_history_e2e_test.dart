// Đầu cuối với server TypeScript thật: lịch sử mở khóa đi qua bảng riêng, máy khác xem được, kho không bị đụng.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';

import '../helpers/node_server.dart';

const _user = 'lich.su';
const _pass = 'mat-khau-lich-su-123';

Future<VaultController> _device(Directory root, String name) async {
  final dir = Directory('${root.path}${Platform.pathSeparator}$name')..createSync(recursive: true);
  final c = VaultController();
  await c.init(dir: dir);
  addTearDown(c.dispose);
  return c;
}

Future<void> _idle(VaultController c) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (c.syncStatus != SyncStatus.idle || c.lastSync == null) {
    if (DateTime.now().isAfter(end)) fail('quá thời gian chờ đồng bộ: ${c.syncError}');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';

  test('máy B thấy lịch sử của máy A và của chính nó', skip: skip, timeout: const Timeout(Duration(minutes: 3)), () async {
    final server = await NodeServer.start();
    addTearDown(server.stop);
    final tmp = Directory.systemTemp.createTempSync('vk_hist_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final a = await _device(tmp, 'a');
    expect(await a.signUpWithServer(url: server.url, username: _user, password: _pass), isNull);
    a.confirmRecoverySaved();
    await a.syncNow();
    await _idle(a);
    await a.setLockAfter(0);
    await a.lock();
    expect(await a.unlockWithPassphrase('sai-mat-khau-1'), isFalse);
    expect(await a.unlockWithPassphrase(_pass), isTrue);
    await a.syncNow();
    await _idle(a);

    final b = await _device(tmp, 'b');
    expect((await b.signInWithServer(url: server.url, username: _user, password: _pass)).error, isNull);
    expect(await b.refreshUnlockHistory(), isNull);
    expect([for (final e in b.unlockEvents) '${e.method}:${e.ok}:${e.deviceId == a.deviceId}'],
        ['signIn:true:false', 'password:true:true', 'password:false:true']);
    expect(b.data.extra, isEmpty);
    await _idle(b);

    // Khóa giữa lúc đang đồng bộ: kết quả bị bỏ, và lần mở sau vẫn đồng bộ bình thường.
    await a.lock();
    expect(await a.unlockWithPassphrase(_pass), isTrue);
    await _idle(a);
    final running = a.syncNow();
    await a.lock();
    await running;
    expect(a.syncStatus, isNot(SyncStatus.syncing));
    expect(await a.unlockWithPassphrase(_pass), isTrue, reason: '${a.error} ${a.phase} ${a.syncError}');
    final before = a.lastSync!;
    await a.syncNow();
    await _idle(a);
    expect(a.lastSync!.isAfter(before), isTrue);
    await a.lock();
    await b.lock();
  });
}
