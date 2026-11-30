// Đầu cuối: tài khoản bị xóa ở máy chủ trong khi app còn giữ kho (VaultController thật, server TypeScript thật).
// Bỏ qua nếu máy không có Node.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/sync/cloudflare_sync.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/node_server.dart';

const _user = 'rejected.user';
const _pass = 'mat-khau-bi-tu-choi-123';
const _next = 'mat-khau-sau-khi-tach-456';

Future<void> _until(bool Function() cond) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('quá thời gian chờ');
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
}

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';

  test('tài khoản bị xóa: app giữ kho, báo phiên bị từ chối, và chuyển được sang chỉ dùng trên máy', skip: skip, () async {
    final server = await NodeServer.start();
    addTearDown(server.stop);
    final tmp = Directory.systemTemp.createTempSync('vk_rejected_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final c = VaultController();
    await c.init(dir: tmp);
    await c.createVault(_pass);
    c.confirmRecoverySaved();
    expect(await c.connectServer(url: server.url, username: _user, password: _pass, register: true, uploadConfirmed: true), isA<ConnectDone>());
    await _until(() => c.lastSync != null && c.syncStatus == SyncStatus.idle);
    expect(c.sessionRejected, isFalse);
    // Còn phiên tốt thì không có gì để tách.
    await c.keepLocalOnly();
    expect(c.cfSession, isNotNull);

    // Xóa tài khoản từ một thiết bị khác.
    final api = CloudflareApi();
    addTearDown(api.close);
    final key = await CloudflareApi.deriveAuthKey(_user, _pass);
    await CloudflareSync(api, await api.login(server.url, _user, key, 'máy khác')).deleteAccount(key);

    c.upsert(Item.create(type: ItemType.login, title: 'thêm sau khi bị xóa', clock: c.clock, values: {'username': 'u'}));
    await c.syncNow();
    expect(c.sessionRejected, isTrue);
    expect(c.takeSessionRejectedPrompt(), isTrue);
    expect(c.takeSessionRejectedPrompt(), isFalse, reason: 'hộp thoại chỉ tự mở một lần');
    expect(c.data.items.map((i) => i.title), ['thêm sau khi bị xóa']);
    // Đăng xuất thường không được tự xóa kho.
    expect(await c.signOutCloudflare(), isFalse);
    expect(c.phase, Phase.unlocked);

    // Mở lại app: trạng thái còn đó, nên màn khóa cảnh báo đúng được.
    await c.lock();
    c.dispose();
    final again = VaultController();
    addTearDown(again.dispose);
    await again.init(dir: tmp);
    expect(again.phase, Phase.locked);
    expect(again.sessionRejected, isTrue);
    expect(await again.unlockWithPassphrase(_pass), isTrue);

    await again.keepLocalOnly();
    expect(again.sessionRejected, isFalse);
    expect(again.cfSession, isNull);
    expect(again.provider, isNull);
    expect(again.signedInToServer, isFalse);
    expect(again.syncStatus, SyncStatus.off);
    expect(again.data.items, hasLength(1));
    expect(await again.changeVaultPassword(_pass, _next), isNull, reason: 'không còn gắn máy chủ thì đổi mật khẩu được');
    await again.lock();
    expect(await again.unlockWithPassphrase(_next), isTrue);
    expect(again.data.items, hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('mất mạng không bị coi là phiên bị từ chối', skip: skip, () async {
    final server = await NodeServer.start();
    addTearDown(server.stop);
    final tmp = Directory.systemTemp.createTempSync('vk_offline_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final c = VaultController();
    addTearDown(c.dispose);
    await c.init(dir: tmp);
    await c.createVault(_pass);
    c.confirmRecoverySaved();
    expect(await c.connectServer(url: server.url, username: 'offline.user', password: _pass, register: true, uploadConfirmed: true), isA<ConnectDone>());
    await _until(() => c.lastSync != null && c.syncStatus == SyncStatus.idle);

    server.stop();
    await server.process.exitCode;
    await c.syncNow();
    expect(c.syncStatus, SyncStatus.error);
    expect(c.sessionRejected, isFalse);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
