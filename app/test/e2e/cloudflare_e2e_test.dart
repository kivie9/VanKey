// Đầu cuối: client Dart thật nói chuyện với server TypeScript thật (chạy bằng Node, lưu trong bộ nhớ).
// Bỏ qua nếu máy không có Node.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/sync/cloudflare_sync.dart';
import 'package:vankey/core/sync/record_sync.dart';
import 'package:vankey/core/sync/sync_provider.dart';
import 'package:vankey/core/vault/hlc.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/record_codec.dart';
import 'package:vankey/core/vault/vault_session.dart';

import '../helpers/node_server.dart';

const _fast = Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024);
const _username = 'test.user';

Future<void> main() async {
  final hasNode = await NodeServer.available();
  final skip = hasNode ? null : 'Không có Node trên máy này';

  late NodeServer server;
  late CloudflareApi api;
  setUpAll(() async {
    if (hasNode) server = await NodeServer.start();
    api = CloudflareApi();
  });
  tearDownAll(() {
    if (hasNode) server.stop();
    api.close();
  });

  Future<String> authKey(String pw) => CloudflareApi.deriveAuthKey(_username, pw, params: _fast);

  test('khóa đăng nhập: cùng tên đăng nhập+mật khẩu ra cùng khóa; khác mật khẩu hoặc khác tên ra khóa khác; tên không phân biệt hoa thường', () async {
    final a = await CloudflareApi.deriveAuthKey(_username, 'mật khẩu', params: _fast);
    expect(await CloudflareApi.deriveAuthKey('TEST.User', 'mật khẩu', params: _fast), a);
    expect(await CloudflareApi.deriveAuthKey(_username, 'mật khẩu 2', params: _fast), isNot(a));
    expect(await CloudflareApi.deriveAuthKey('khac.user', 'mật khẩu', params: _fast), isNot(a));
    expect(base64.decode(a), hasLength(32));
    expect(a.contains('mật khẩu'), isFalse);
  });

  test('khóa đăng nhập chuẩn hóa NFKC: chữ Việt dựng sẵn và tổ hợp ra cùng khóa; khóa cũ chỉ khác khi byte khác', () async {
    const nfc = 'mật khẩu'; // "mật khẩu" dựng sẵn
    const nfd = 'mật khẩu'; // cùng chữ, dấu rời
    expect(nfc == nfd, isFalse);
    final a = await CloudflareApi.deriveAuthKey(_username, nfc, params: _fast);
    expect(await CloudflareApi.deriveAuthKey(_username, nfd, params: _fast), a);
    expect(CloudflareApi.hasLegacyAuthKey(nfc), isFalse);
    expect(CloudflareApi.hasLegacyAuthKey(nfd), isTrue);
    expect(await CloudflareApi.deriveLegacyAuthKey(_username, nfc, params: _fast), a, reason: 'mật khẩu đã chuẩn: khóa cũ = khóa mới');
    expect(await CloudflareApi.deriveLegacyAuthKey(_username, nfd, params: _fast), isNot(a));
  });

  test('đăng ký, đăng nhập, sai mật khẩu, tên đăng nhập sai quy tắc', skip: skip, () async {
    final key = await authKey('mật-khẩu-tài-khoản');
    final s = await api.register(server.url, _username, key, 'Máy A');
    expect(s.accessToken, isNotEmpty);
    expect(s.username, _username);

    await expectLater(api.register(server.url, _username, key, 'Máy A'), throwsA(isA<CloudflareApiException>().having((e) => e.status, 'status', 409)));
    final login = await api.login(server.url, _username, key, 'Máy B');
    expect(login.accountId, s.accountId);

    await expectLater(
      api.login(server.url, _username, await authKey('sai'), 'X'),
      throwsA(isA<CloudflareApiException>().having((e) => e.status, 'status', 401)),
    );
    await expectLater(
      api.register(server.url, 'a', key, 'X'),
      throwsA(isA<CloudflareApiException>().having((e) => e.status, 'status', 400)),
    );
  });

  test('làm mới token: nhiều lời gọi cùng lúc chỉ làm mới một lần, chờ lưu token xong, thiết bị không bị gỡ', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final s0 = await api.register(srv.url, 'refresh.user', await authKey('mk-refresh'), 'Máy A');
    // Access token coi như đã hết hạn: lời gọi kế tiếp nào cũng phải làm mới trước.
    final expired = s0.withTokens(s0.accessToken, s0.refreshToken, DateTime.now().subtract(const Duration(minutes: 1)));
    final saved = <CloudflareSession>[];
    final sync = CloudflareSync(api, expired, onSession: (n) async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      saved.add(n);
    });
    // Màn Thiết bị và đồng bộ chạy cùng lúc (trước đây: gửi cùng một refresh token hai lần → máy chủ gỡ thiết bị).
    final results = await Future.wait([sync.devices(), sync.fetchVault(), sync.devices()]);
    expect(saved, hasLength(1), reason: 'chỉ một lần làm mới');
    expect(sync.session.refreshToken, saved.single.refreshToken, reason: 'token mới đã được lưu trước khi dùng');
    expect((results[0] as List<CloudflareDevice>).single.current, isTrue);
    // Thiết bị vẫn còn hiệu lực: làm mới tiếp được.
    expect(await api.refresh(sync.session), isA<CloudflareSession>());
  });

  test('màn Thiết bị và đăng xuất dùng được khi access token đã hết hạn', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final s0 = await api.register(srv.url, 'logout.user', await authKey('mk-logout'), 'Máy A');
    final expired = s0.withTokens(s0.accessToken, s0.refreshToken, DateTime.now().subtract(const Duration(minutes: 1)));
    final sync = CloudflareSync(api, expired);
    expect(await sync.devices(), hasLength(1));
    await sync.logout();
    // Đăng xuất đã gỡ thiết bị trên máy chủ: refresh token không còn dùng được.
    await expectLater(api.refresh(sync.session), throwsA(isA<SyncAuthException>()));
  });

  test('hai thiết bị đồng bộ kho thật qua HTTP: thêm, gộp, chỉ gửi mục đổi, mã hóa đầu cuối', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final key = await authKey('mk-2');
    final sa = await api.register(srv.url, _username, key, 'Điện thoại');
    final sb = await api.login(srv.url, _username, key, 'Máy tính');

    final (vaultA, _) = await VaultSession.create(passphrase: 'vault-passphrase-1', params: _fast);
    final clockA = HlcClock(node: 'phone');
    final dataA = const VaultData().upsert(Item.create(type: ItemType.login, title: 'GitHub', clock: clockA, values: {'username': 'van', 'password': 'bí-mật-123'}));

    final remoteA = CloudflareSync(api, sa);
    final svcA = RecordSyncService(remoteA);
    final out = await svcA.sync(session: vaultA, local: dataA);
    expect(out.uploaded, isTrue);

    // Máy chủ chỉ thấy bản mã hóa: không chứa mật khẩu hay tên mục ở dạng đọc được.
    final page = await remoteA.changes(0);
    expect(page.records.map((r) => r.id).toSet(), {dataA.items.single.id, VaultRecords.metaId});
    for (final r in page.records) {
      final text = latin1.decode(r.blob);
      expect(text.contains('bí-mật-123'), isFalse);
      expect(text.contains('GitHub'), isFalse);
    }

    // Máy B mở kho từ header trên máy chủ rồi tải các mục về.
    final remoteB = CloudflareSync(api, sb);
    final info = (await remoteB.fetchVault())!;
    await expectLater(VaultSession.openHeaderWithPassphrase(info.header, 'sai'), throwsA(isA<AuthenticationFailedException>()));
    final vaultB = await VaultSession.openHeaderWithPassphrase(info.header, 'vault-passphrase-1');
    final downB = await RecordSyncService(remoteB).sync(session: vaultB, local: const VaultData());
    expect(downB.data.items.single.title, 'GitHub');
    expect(downB.uploaded, isFalse, reason: 'tải về thì không ghi gì lên máy chủ');

    final dataB = downB.data.upsert(Item.create(type: ItemType.login, title: 'Gmail', clock: HlcClock(node: 'laptop')));
    final before = (await remoteB.fetchVault())!.seq;
    final outB = await RecordSyncService(remoteB).sync(session: vaultB, local: dataB, state: downB.state);
    expect(outB.uploaded, isTrue);
    expect((await remoteB.changes(before)).records.map((r) => r.id), [dataB.items.firstWhere((i) => i.title == 'Gmail').id], reason: 'chỉ gửi mục mới');

    // Máy A đồng bộ lại thấy mục của B.
    final outA2 = await svcA.sync(session: vaultA, local: dataA, state: out.state);
    expect(outA2.data.items.map((i) => i.title).toSet(), {'GitHub', 'Gmail'});
    expect(outA2.uploaded, isFalse);
  });

  test('ghi chen thật qua HTTP: bên giữ trạng thái cũ vẫn gộp đủ và hội tụ', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final key = await authKey('mk-3');
    final sa = await api.register(srv.url, _username, key, 'A');
    final sb = await api.login(srv.url, _username, key, 'B');

    final (va, _) = await VaultSession.create(passphrase: 'vault-passphrase-2', params: _fast);
    final ca = HlcClock(node: 'a');
    var da = const VaultData().upsert(Item.create(type: ItemType.login, title: 'A1', clock: ca));
    final seed = (await RecordSyncService(CloudflareSync(api, sa)).sync(session: va, local: da)).state;

    final vb = await VaultSession.openWithPassphrase(seed.baseBytes!, 'vault-passphrase-2');
    var db = VaultData.fromJson(vb.payload);
    db = db.upsert(Item.create(type: ItemType.login, title: 'B1', clock: HlcClock(node: 'b')));
    da = da.upsert(Item.create(type: ItemType.login, title: 'A2', clock: ca));

    // B đẩy lên trước; A (còn giữ trạng thái cũ) đẩy sau → phải gộp, không mất mục nào.
    await RecordSyncService(CloudflareSync(api, sb)).sync(session: vb, local: db, state: seed);
    final outA = await RecordSyncService(CloudflareSync(api, sa)).sync(session: va, local: da, state: seed);
    expect(outA.data.items.map((i) => i.title).toSet(), {'A1', 'A2', 'B1'});
  });

  test('nhiều mục hơn một yêu cầu và một trang: tải lên và tải về đủ', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final s = await api.register(srv.url, _username, await authKey('mk-many'), 'A');
    final (vault, _) = await VaultSession.create(passphrase: 'vault-passphrase-3', params: _fast);
    final clock = HlcClock(node: 'a');
    var data = const VaultData();
    for (var i = 0; i < 230; i++) {
      data = data.upsert(Item.create(type: ItemType.login, title: 'Mục $i', clock: clock));
    }
    final remote = CloudflareSync(api, s);
    await RecordSyncService(remote).sync(session: vault, local: data);
    final other = await VaultSession.openHeaderWithPassphrase((await remote.fetchVault())!.header, 'vault-passphrase-3');
    final down = await RecordSyncService(remote).sync(session: other, local: const VaultData());
    expect(down.data.items, hasLength(230));
  });

  test('refresh tự động khi access token hết hạn, và báo lại token mới', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final s0 = await api.register(srv.url, _username, await authKey('mk-4'), 'A');
    final stale = s0.withTokens(s0.accessToken, s0.refreshToken, DateTime.now().subtract(const Duration(minutes: 1)));
    CloudflareSession? saved;
    final sync = CloudflareSync(api, stale, onSession: (s) => saved = s);
    expect(await sync.fetchVault(), isNull); // chưa có kho, nhưng phải xác thực được
    expect(saved, isNotNull);
    expect(saved!.refreshToken, isNot(s0.refreshToken), reason: 'refresh token phải được xoay vòng');
    expect(sync.session.expiresAt.isAfter(DateTime.now()), isTrue);
  });

  test('thu hồi thiết bị: thiết bị bị gỡ nhận SyncAuthException ngay', skip: skip, () async {
    final srv = await NodeServer.start();
    addTearDown(srv.stop);
    final key = await authKey('mk-5');
    final sa = await api.register(srv.url, _username, key, 'Điện thoại');
    final sb = await api.login(srv.url, _username, key, 'Máy bị mất');

    final list = await api.devices(sa);
    expect(list.map((d) => d.name), containsAll(['Điện thoại', 'Máy bị mất']));
    expect(list.where((d) => d.current).single.name, 'Điện thoại');

    await api.revokeDevice(sa, sb.deviceId);
    await expectLater(CloudflareSync(api, sb).fetchVault(), throwsA(isA<SyncAuthException>()));
    expect((await api.devices(sa)).length, 1);
  });

  test('mất kết nối: ném SyncNetworkException (không phải lỗi khác)', () async {
    final unreachable = CloudflareSync(
      api,
      CloudflareSession(
        baseUrl: 'http://127.0.0.1:1',
        accessToken: 'x',
        refreshToken: 'y',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        deviceId: 'd',
        accountId: 'a',
        username: _username,
      ),
    );
    await expectLater(unreachable.fetchVault(), throwsA(isA<SyncNetworkException>()));
  });
}
