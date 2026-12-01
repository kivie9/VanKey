// Phiên đăng nhập bị lộ (chỉ có token, không có khóa kho) ghi khe khóa hỏng lên máy chủ: máy khác không được nhận,
// nếu không kho trên máy đó sẽ không mở lại được bằng mật khẩu hay mã khôi phục.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/sync/cloudflare_sync.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/node_server.dart';

const _user = 'khe.khoa.hong';
const _pass = 'mat-khau-khe-khoa-123';

Future<void> _until(bool Function() cond) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('quá thời gian chờ');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';

  test('khe khóa hỏng trên máy chủ không làm hỏng kho trên máy', skip: skip, timeout: const Timeout(Duration(minutes: 3)), () async {
    final server = await NodeServer.start();
    addTearDown(server.stop);
    final tmp = Directory.systemTemp.createTempSync('vk_bad_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on Object {
        // Windows có thể còn giữ file một lúc.
      }
    });
    final c = VaultController();
    await c.init(dir: tmp);
    addTearDown(c.dispose);
    expect(await c.signUpWithServer(url: server.url, username: _user, password: _pass), isNull);
    c.confirmRecoverySaved();
    c.upsert(Item.create(type: ItemType.note, title: 'N', clock: c.clock, values: {'content': '1'}));
    await c.syncNow();
    await _until(() => c.syncStatus == SyncStatus.idle && c.lastSync != null);

    // Kẻ có token: giữ nguyên cấu trúc header, tăng slotsRev và làm hỏng phần khóa đã bọc.
    final api = CloudflareApi();
    addTearDown(api.close);
    final thief = CloudflareSync(api, c.cfSession!);
    final info = (await thief.fetchVault())!;
    final header = jsonDecode(jsonEncode(info.header)) as Map<String, dynamic>;
    header['slotsRev'] = ((header['slotsRev'] as int?) ?? 0) + 100;
    for (final slot in header['keyslots'] as List) {
      final wrap = (slot as Map<String, dynamic>)['wrap'] as Map<String, dynamic>;
      for (final k in wrap.keys.toList()) {
        final v = wrap[k];
        if (v is String && v.length > 20) wrap[k] = base64.encode(List<int>.filled(base64.decode(v).length, 7));
      }
    }
    await thief.updateHeader(header, info.headerVersion);

    await c.syncNow();
    await _until(() => c.syncStatus != SyncStatus.syncing);
    await c.lock();
    expect(await c.unlockWithPassphrase(_pass), isTrue, reason: 'mật khẩu phải vẫn mở được kho trên máy');
    await _until(() => c.syncStatus != SyncStatus.syncing);
    await c.syncNow();
    await _until(() => c.syncStatus != SyncStatus.syncing);
    expect(c.serverKeysUntrusted, isTrue, reason: 'người dùng phải được báo');

    // Sửa từ máy còn kho: máy chủ nhận lại khe thật, máy mới đăng nhập được.
    expect(await c.repairServerKeys(), isNull);
    await _until(() => c.syncStatus != SyncStatus.syncing);
    expect(c.serverKeysUntrusted, isFalse);
    final other = VaultController();
    await other.init(dir: Directory('${tmp.path}${Platform.pathSeparator}moi')..createSync());
    final r = await other.signInWithServer(url: server.url, username: _user, password: _pass);
    expect(r.error, isNull);
    expect(other.data.items.single.title, 'N');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _until(() => other.syncStatus != SyncStatus.syncing && c.syncStatus != SyncStatus.syncing);
    await other.debugResetRegistration;
    await c.debugResetRegistration;
    other.dispose();
  });
}
