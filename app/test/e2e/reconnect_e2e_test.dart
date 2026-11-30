// Đầu cuối: nối lại kho đang có trên máy (đăng nhập lại, tạo lại tài khoản) với server TypeScript thật.
// Bỏ qua nếu máy không có Node.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/sync/cloudflare_sync.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/node_server.dart';

const _user = 'reconnect.user';
const _old = 'mat-khau-cu-cua-kho-123';
const _new = 'mat-khau-moi-cua-kho-456';

late NodeServer _server;
late Directory _tmp;
late CloudflareApi _api;

VaultController _newController() {
  final c = VaultController();
  addTearDown(c.dispose);
  return c;
}

Future<VaultController> _device(String name) async {
  final dir = Directory('${_tmp.path}${Platform.pathSeparator}$name')..createSync(recursive: true);
  final c = _newController();
  await c.init(dir: dir);
  return c;
}

Future<void> _sync(VaultController c) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (c.syncStatus == SyncStatus.syncing) {
    if (DateTime.now().isAfter(end)) fail('đồng bộ quá lâu');
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  await c.syncNow();
}

Future<void> _synced(VaultController c) async {
  await _sync(c);
  expect(c.syncStatus, SyncStatus.idle, reason: c.syncError);
}

void _add(VaultController c, String title) =>
    c.upsert(Item.create(type: ItemType.login, title: title, clock: c.clock, values: {'username': 'u'}));

Set<String> _titles(VaultController c) => c.data.items.map((i) => i.title).toSet();

Future<ConnectResult> _connect(VaultController c, String password, {String user = _user, bool register = false, bool confirmed = false, String? vaultPassword}) =>
    c.connectServer(url: _server.url, username: user, password: password, register: register, uploadConfirmed: confirmed, vaultPassword: vaultPassword);

/// Máy A tạo tài khoản kèm kho có [items], máy B đăng nhập tải về.
Future<(VaultController, VaultController)> _pair(List<String> items) async {
  final a = await _device('a');
  await a.createVault(_old);
  a.confirmRecoverySaved();
  expect(await _connect(a, _old, register: true, confirmed: true), isA<ConnectDone>());
  for (final t in items) {
    _add(a, t);
  }
  await _synced(a);
  final b = await _device('b');
  expect((await b.signInWithServer(url: _server.url, username: _user, password: _old)).error, isNull);
  await _synced(b);
  return (a, b);
}

Future<void> _deleteAccount(String password) async {
  final key = await CloudflareApi.deriveAuthKey(_user, password);
  await CloudflareSync(_api, await _api.login(_server.url, _user, key, 'quản trị')).deleteAccount(key);
}

/// Số thiết bị còn hiệu lực của tài khoản, không tính phiên dùng để đếm.
Future<int> _otherDevices(String user, String password) async {
  final s = await _api.login(_server.url, user, await CloudflareApi.deriveAuthKey(user, password), 'đếm');
  final remote = CloudflareSync(_api, s);
  final n = (await remote.devices()).length - 1;
  await remote.logout();
  return n;
}

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';
  const timeout = Timeout(Duration(minutes: 4));

  setUp(() async {
    if (skip != null) return;
    _server = await NodeServer.start();
    _tmp = Directory.systemTemp.createTempSync('vk_reconnect_');
    _api = CloudflareApi();
  });

  tearDown(() {
    if (skip != null) return;
    _api.close();
    _server.stop();
    try {
      _tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows còn giữ file một lúc: bỏ qua.
    }
  });

  test('tạo lại tài khoản: phải đúng mật khẩu kho và phải xác nhận; xác nhận xong kho và lịch sử lên đủ', skip: skip, timeout: timeout, () async {
    final (a, _) = await _pair(['một', 'hai']);
    final history = a.unlockEvents.length;
    await a.lock();
    expect(await a.unlockWithPassphrase(_old), isTrue);
    await _synced(a);
    expect(a.unlockEvents.length, greaterThan(history));
    await _deleteAccount(_old);
    await _sync(a);
    expect(a.sessionRejected, isTrue);

    expect(await _connect(a, _new, register: true, confirmed: true), isA<ConnectFailed>(), reason: 'khác mật khẩu kho');
    expect(await _connect(a, _old, register: true), isA<ConnectNeedsUploadConfirm>());
    await expectLater(
      _api.login(_server.url, _user, await CloudflareApi.deriveAuthKey(_user, _old), 'x'),
      throwsA(isA<CloudflareApiException>()),
      reason: 'chưa xác nhận thì chưa tạo tài khoản',
    );
    expect(a.sessionRejected, isTrue);

    final done = await _connect(a, _old, register: true, confirmed: true);
    expect(done, isA<ConnectDone>().having((d) => d.syncError, 'syncError', isNull));
    expect(a.sessionRejected, isFalse);

    final c = await _device('c');
    expect((await c.signInWithServer(url: _server.url, username: _user, password: _old)).error, isNull);
    expect(_titles(c), {'một', 'hai'});
    await _synced(c);
    expect(await c.refreshUnlockHistory(), isNull);
    final onC = {for (final e in c.unlockEvents) e.id};
    expect(onC, containsAll([for (final e in a.unlockEvents) e.id]), reason: 'lịch sử đã gửi trước đây phải được gửi lại');
  });

  test('đăng nhập vào tài khoản chưa có kho: chỉ tải lên sau khi xác nhận; không để lại thiết bị thừa', skip: skip, timeout: timeout, () async {
    final a = await _device('a');
    await a.createVault(_old);
    a.confirmRecoverySaved();
    _add(a, 'riêng');
    final key = await CloudflareApi.deriveAuthKey(_user, _old);
    await _api.logout(await _api.register(_server.url, _user, key, 'máy khác'));

    expect(await _connect(a, _old), isA<ConnectNeedsUploadConfirm>());
    expect(a.provider, isNull);
    final s = await _api.login(_server.url, _user, key, 'xem');
    expect(await CloudflareSync(_api, s).fetchVault(), isNull);
    await _api.logout(s);
    expect(await _otherDevices(_user, _old), 0);

    expect(await _connect(a, _old, confirmed: true), isA<ConnectDone>());
    expect(await _otherDevices(_user, _old), 1);
  });

  test('tài khoản đang giữ kho khác: từ chối, hai kho giữ nguyên', skip: skip, timeout: timeout, () async {
    final a = await _device('a');
    await a.createVault(_old);
    a.confirmRecoverySaved();
    expect(await _connect(a, _old, register: true, confirmed: true), isA<ConnectDone>());
    _add(a, 'của A');
    await _synced(a);

    final other = await _device('other');
    await other.createVault(_old);
    other.confirmRecoverySaved();
    _add(other, 'của máy khác');
    final result = await _connect(other, _old, confirmed: true);
    expect(result, isA<ConnectFailed>().having((f) => f.message, 'message', contains('kho khác')));
    expect(other.provider, isNull);
    expect(_titles(other), {'của máy khác'});
    expect(await _otherDevices(_user, _old), 1);
    await _synced(a);
    expect(_titles(a), {'của A'});
  });

  test('bị đăng xuất vì đổi mật khẩu ở máy khác: đăng nhập lại giữ sửa chưa gửi, mục đã xóa không sống lại', skip: skip, timeout: timeout, () async {
    final (a, b) = await _pair(['giữ', 'sẽ bị xóa']);
    expect(await a.changeVaultPassword(_old, _new), isNull);
    a.purge(a.data.items.firstWhere((i) => i.title == 'sẽ bị xóa'));
    await _synced(a);

    _add(b, 'B thêm khi đã bị đăng xuất');
    await _sync(b);
    expect(b.sessionRejected, isTrue);

    expect(await _connect(b, _old), isA<ConnectFailed>(), reason: 'mật khẩu cũ không còn đăng nhập được');
    final done = await _connect(b, _new);
    expect(done, isA<ConnectDone>().having((d) => d.passwordChanged, 'passwordChanged', isTrue).having((d) => d.syncError, 'syncError', isNull));
    expect(b.sessionRejected, isFalse);
    expect(b.conflicts, isEmpty);
    expect(_titles(b), {'giữ', 'B thêm khi đã bị đăng xuất'});
    await _synced(a);
    expect(_titles(a), _titles(b));

    await b.lock();
    expect(await b.unlockWithPassphrase(_old), isFalse);
    expect(await b.unlockWithPassphrase(_new), isTrue);
    await _synced(b);
  });

  test('hai máy đổi khe khóa riêng rẽ: theo máy chủ và báo mã khôi phục đã đổi', skip: skip, timeout: timeout, () async {
    final (a, b) = await _pair(['chung']);
    expect(await a.changeVaultPassword(_old, _new), isNull);
    await _synced(a);
    await _sync(b);
    expect(b.sessionRejected, isTrue);
    final mine = await b.newRecoveryKey(); // làm được khi không có máy chủ, cùng phiên bản khe khóa với máy A

    final done = await _connect(b, _new);
    expect(done, isA<ConnectDone>().having((d) => d.passwordChanged, 'passwordChanged', isTrue).having((d) => d.recoveryChanged, 'recoveryChanged', isTrue));
    await b.lock();
    expect(await b.unlockWithRecovery(mine), isFalse);
    expect(await b.unlockWithPassphrase(_new), isTrue);
    await _synced(b);
  });

  test('tạo lại từ máy còn mật khẩu cũ: máy mật khẩu mới phải được hỏi, cuối cùng mọi máy cùng một mật khẩu', skip: skip, timeout: timeout, () async {
    final (a, b) = await _pair(['chung']);
    // B đổi mật khẩu (A bị đăng xuất và chưa hề nhận mật khẩu mới), rồi tài khoản mất.
    expect(await b.changeVaultPassword(_old, _new), isNull);
    await _synced(b);
    await _deleteAccount(_new);
    await _sync(a);
    await _sync(b);
    expect((a.sessionRejected, b.sessionRejected), (true, true));

    expect(await _connect(a, _old, register: true, confirmed: true), isA<ConnectDone>());

    final asked = await _connect(b, _old);
    expect(asked, isA<ConnectNeedsVaultPassword>().having((r) => r.onServer, 'onServer', isFalse));
    expect(b.sessionRejected, isTrue, reason: 'chưa trả lời thì chưa nối');
    await _synced(a); // B chưa ghi gì: A vẫn nguyên phiên và mật khẩu cũ
    expect(await _connect(b, _old, vaultPassword: 'sai-mat-khau-kho-789'), isA<ConnectFailed>());
    expect(await _connect(b, _old, vaultPassword: _new), isA<ConnectDone>().having((d) => d.syncError, 'syncError', isNull));

    await _sync(a);
    expect(a.sessionRejected, isTrue, reason: 'đổi mật khẩu tài khoản đăng xuất máy khác');
    expect(await _connect(a, _new), isA<ConnectDone>().having((d) => d.passwordChanged, 'passwordChanged', isTrue));
    for (final c in [a, b]) {
      await c.lock();
      expect(await c.unlockWithPassphrase(_new), isTrue);
      await _synced(c);
    }
    final fresh = await _device('c');
    final signIn = await fresh.signInWithServer(url: _server.url, username: _user, password: _new);
    expect(signIn.error, isNull);
    expect(_titles(fresh), {'chung'});
  });

  for (final staleFirst in [true, false]) {
    test('sau khi tạo lại, mục đã xóa vĩnh viễn không còn khi cả hai máy đã nối (${staleFirst ? 'máy chưa biết lệnh xóa' : 'máy đã xóa'} nối trước)', skip: skip, timeout: timeout, () async {
      final (a, b) = await _pair(['giữ', 'sẽ bị xóa']);
      // A xóa và đồng bộ; B chưa kịp tải lệnh xóa thì tài khoản mất.
      a.purge(a.data.items.firstWhere((i) => i.title == 'sẽ bị xóa'));
      await _synced(a);
      await _deleteAccount(_old);
      await _sync(a);
      await _sync(b);

      final first = staleFirst ? b : a;
      final second = staleFirst ? a : b;
      expect(await _connect(first, _old, register: true, confirmed: true), isA<ConnectDone>());
      if (staleFirst) expect(_titles(first), contains('sẽ bị xóa'), reason: 'đúng như cảnh báo trước khi tải lên');
      expect(await _connect(second, _old), isA<ConnectDone>().having((d) => d.syncError, 'syncError', isNull));
      await _synced(first);
      expect(_titles(a), {'giữ'});
      expect(_titles(b), {'giữ'});
    });
  }
}
