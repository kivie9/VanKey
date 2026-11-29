// Đồng bộ theo từng mục, với máy chủ giả trong bộ nhớ.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/sync/record_sync.dart';
import 'package:vankey/core/sync/sync_provider.dart';
import 'package:vankey/core/sync/sync_service.dart';
import 'package:vankey/core/vault/hlc.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/record_codec.dart';
import 'package:vankey/core/vault/vault_session.dart';

const _fast = Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024);
const _pass = 'mat-khau-kho-du-dai';

/// Một thiết bị: phiên kho, dữ liệu, trạng thái đồng bộ và đồng hồ riêng.
class _Device {
  _Device(this.store, this.session, String node, {int Function()? nowMs}) : clock = HlcClock(node: node, nowMs: nowMs);
  final FakeRecordStore store;
  final VaultSession session;
  final HlcClock clock;
  VaultData data = const VaultData();
  SyncState state = const SyncState();

  Future<SyncOutcome> sync() async {
    final out = await RecordSyncService(store, delay: (_) async {}).sync(session: session, local: data, state: state);
    data = out.data..observeVersions(clock);
    state = out.state;
    return out;
  }

  Item add(String title, {String group = ''}) {
    final i = Item.create(type: ItemType.login, title: title, clock: clock, group: group);
    data = data.upsert(i);
    return i;
  }

  void rename(String id, String title) => data = data.upsert(data.byId(id)!.edit(clock: clock, title: title));

  Set<String> get titles => {for (final i in data.items) i.title};
}

Future<(_Device, _Device)> _pair({int pageSize = 100, int Function()? nowB}) async {
  final store = FakeRecordStore(pageSize: pageSize);
  final (session, _) = await VaultSession.create(passphrase: _pass, params: _fast);
  final a = _Device(store, session, 'a');
  await a.sync();
  final other = await VaultSession.openHeaderWithPassphrase(store.info!.header, _pass);
  final b = _Device(store, other, 'b', nowMs: nowB);
  await b.sync();
  return (a, b);
}

void main() {
  test('vector bản ghi chung với bản web (records-v2.json) vẫn mở được: định dạng không bị đổi lặng lẽ', () async {
    final web = jsonDecode(File('test/vectors/web-v1.json').readAsStringSync()) as Map<String, dynamic>;
    final rec = jsonDecode(File('test/vectors/records-v2.json').readAsStringSync()) as Map<String, dynamic>;
    final session = await VaultSession.openHeaderWithPassphrase(rec['header'] as Map<String, dynamic>, (web['vault'] as Map)['passphraseNfd'] as String);
    final records = <String, Map<String, dynamic>>{};
    for (final r in (rec['records'] as List).cast<Map<String, dynamic>>()) {
      final content = await session.openRecord(r['id'] as String, base64.decode(r['blobB64'] as String), rec['keyEpoch'] as int);
      expect(content, r['content']);
      VaultRecords.check(r['id'] as String, content);
      records[r['id'] as String] = content;
    }
    final payload = VaultData.fromJson((web['vault'] as Map)['payload'] as Map<String, dynamic>);
    expect(VaultRecords.join(records).items.map((i) => i.id).toSet(), payload.items.map((i) => i.id).toSet());
  });
  test('lần đầu tạo kho trên máy chủ; mỗi mục là một dòng, không lộ nội dung', () async {
    final (a, _) = await _pair();
    final item = a.add('Bí-mật-GitHub');
    expect((await a.sync()).uploaded, isTrue);
    expect(a.store.records.keys.toSet(), {item.id, VaultRecords.metaId});
    for (final r in a.store.records.values) {
      expect(utf8.decode(r.blob, allowMalformed: true), isNot(contains('GitHub')));
      expect((r.blob.length - 40) % RecordCodec.paddingBlock, 0, reason: 'kích thước đã đệm');
    }
  });

  test('chỉ gửi mục đã đổi; không đổi gì thì không gửi gì', () async {
    final (a, b) = await _pair();
    final ids = [for (var i = 0; i < 5; i++) a.add('M$i').id];
    await a.sync();
    await b.sync();
    a.store.written.clear();

    expect((await a.sync()).uploaded, isFalse);
    expect((await b.sync()).uploaded, isFalse);
    expect(a.store.written, isEmpty);

    a.rename(ids[2], 'M2 mới');
    await a.sync();
    expect(a.store.written, [ids[2]]);
    final out = await b.sync();
    expect(out.changedLocal, isTrue);
    expect(b.titles, contains('M2 mới'));
    expect(a.store.written, [ids[2]], reason: 'máy nhận không ghi lại');
  });

  test('xóa vĩnh viễn lan sang máy kia; thùng rác cũng vậy', () async {
    final (a, b) = await _pair();
    final x = a.add('X'), y = a.add('Y');
    await a.sync();
    await b.sync();
    a.data = a.data.purge(x.id, clock: a.clock);
    a.data = a.data.upsert(a.data.byId(y.id)!.moveToTrash(clock: a.clock));
    await a.sync();
    await b.sync();
    expect(b.data.byId(x.id), isNull);
    expect(b.data.tombstones.map((t) => t.id), contains(x.id));
    expect(b.data.byId(y.id)!.deletedAt, isNotNull);
  });

  test('hai máy sửa cùng một mục: bản sửa sau thắng và có ghi nhận xung đột, hai bên hội tụ', () async {
    final (a, b) = await _pair();
    final x = a.add('X');
    await a.sync();
    await b.sync();
    a.rename(x.id, 'sửa ở A');
    await Future<void>.delayed(const Duration(milliseconds: 3));
    b.rename(x.id, 'sửa ở B');
    await a.sync();
    final out = await b.sync();
    expect(out.conflicts.map((c) => c.id), [x.id]);
    expect(b.titles, {'sửa ở B'});
    await a.sync();
    expect(a.titles, {'sửa ở B'});
  });

  test('máy chạy giờ chậm: sửa SAU khi đã nhận bản mới vẫn được coi là mới hơn', () async {
    final (a, b) = await _pair(nowB: () => 1000); // đồng hồ B chậm hàng chục năm
    final x = a.add('X');
    await a.sync();
    await b.sync();
    b.rename(x.id, 'B sửa sau');
    expect(b.data.byId(x.id)!.version > Hlc.parse(x.hlc), isTrue);
    await b.sync();
    await a.sync();
    expect(a.titles, {'B sửa sau'});
  });

  test('máy khác ghi chen ngay trước lúc gửi: dòng bị lệch phiên bản được gộp lại rồi gửi', () async {
    final (a, b) = await _pair();
    final x = a.add('X');
    await a.sync();
    await b.sync();
    b.rename(x.id, 'B chen ngang');
    b.add('của B');
    await Future<void>.delayed(const Duration(milliseconds: 3));
    a.rename(x.id, 'A sửa sau cùng');
    a.add('của A');
    a.store.beforePush = () async => b.sync();
    final out = await a.sync();
    expect(a.titles, {'A sửa sau cùng', 'của A', 'của B'});
    expect(out.conflicts.map((c) => c.id), [x.id]);
    await b.sync();
    expect(b.titles, a.titles);
  });

  test('mất mạng giữa chừng khi gửi nhiều đợt: lần sau gửi tiếp, không mất và không nhân đôi', () async {
    final (a, b) = await _pair();
    for (var i = 0; i < 45; i++) {
      a.add('M$i');
    }
    var pushes = 0;
    Future<void> arm() async {
      pushes++;
      a.store.failPushes = 100; // từ đợt thứ hai trở đi mất mạng hẳn
    }

    final before = a.state;
    a.store.beforePush = () async {
      a.store.beforePush = arm;
    };
    await expectLater(a.sync(), throwsA(isA<SyncNetworkException>()));
    expect(pushes, 1);
    expect(identical(a.state, before), isTrue, reason: 'lỗi thì không lưu trạng thái mới');
    a.store.failPushes = 0;
    final out = await a.sync();
    expect(out.conflicts, isEmpty);
    await b.sync();
    expect(b.data.items, hasLength(45));
  });

  test('phân trang: tải đủ qua nhiều trang', () async {
    final (a, b) = await _pair(pageSize: 4);
    for (var i = 0; i < 15; i++) {
      a.add('M$i');
    }
    await a.sync();
    await b.sync();
    expect(b.data.items, hasLength(15));
  });

  test('máy chủ trả lại phiên bản cũ của một dòng: bỏ qua, giữ bản đang có', () async {
    final (a, b) = await _pair();
    final x = a.add('bản 1');
    await a.sync();
    final old = a.store.records[x.id]!;
    a.rename(x.id, 'bản 2');
    await a.sync();
    await b.sync();
    // Máy chủ phát lại dòng cũ với seq mới.
    final seq = a.store.info!.seq + 1;
    a.store.records[x.id] = RemoteRecord(id: x.id, rev: old.rev, seq: seq, blob: old.blob);
    await b.sync();
    expect(b.titles, {'bản 2'});
  });

  test('một dòng bị sửa hoặc tráo: dừng cả lần đồng bộ, dữ liệu trên máy giữ nguyên', () async {
    final (a, b) = await _pair();
    final x = a.add('X'), y = a.add('Y');
    await a.sync();
    final rx = a.store.records[x.id]!, ry = a.store.records[y.id]!;
    a.store.records[x.id] = RemoteRecord(id: x.id, rev: rx.rev, seq: rx.seq, blob: ry.blob); // tráo nội dung
    await expectLater(b.sync(), throwsA(isA<AuthenticationFailedException>()));
    expect(b.data.items, isEmpty);

    final broken = Uint8List.fromList(rx.blob)..[30] ^= 1;
    a.store.records[x.id] = RemoteRecord(id: x.id, rev: rx.rev, seq: rx.seq, blob: broken);
    await expectLater(b.sync(), throwsA(isA<AuthenticationFailedException>()));
  });

  test('máy chủ giấu mất dòng không làm mất mục trên máy', () async {
    final (a, b) = await _pair();
    final x = a.add('X');
    await a.sync();
    await b.sync();
    b.store.records.remove(x.id);
    await b.sync();
    expect(b.titles, {'X'});
  });

  test('kho trên máy chủ bị xóa rồi tạo lại: máy đang dùng tải kho của nó lên lại', () async {
    final (a, b) = await _pair();
    a.add('X');
    await a.sync();
    await b.sync();
    a.store
      ..info = null
      ..records.clear();
    expect((await b.sync()).uploaded, isTrue);
    expect(b.titles, {'X'});
    expect(a.store.records, hasLength(2));
    await a.sync();
    expect(a.titles, {'X'});
  });

  test('đổi mật khẩu ở một máy: khe khóa mới lên máy chủ và máy kia nhận được', () async {
    final (a, b) = await _pair();
    await a.session.changePassphrase('mat-khau-moi-du-dai', params: _fast);
    await a.sync();
    await b.sync();
    expect(b.session.slotsRev, a.session.slotsRev);
    await VaultSession.openHeaderWithPassphrase(a.store.info!.header, 'mat-khau-moi-du-dai');
    await expectLater(VaultSession.openHeaderWithPassphrase(a.store.info!.header, _pass), throwsA(isA<AuthenticationFailedException>()));
  });

  test('hai máy xếp nhóm khác thứ tự: đồng bộ vài vòng thì đứng yên, không thay nhau ghi', () async {
    final (a, b) = await _pair();
    a.add('a', group: 'Một');
    await a.sync();
    b.add('b', group: 'Hai');
    await b.sync();
    for (var i = 0; i < 3; i++) {
      await a.sync();
      await b.sync();
    }
    a.store.written.clear();
    await a.sync();
    await b.sync();
    await a.sync();
    expect(a.store.written, isEmpty);
    expect(a.data.groups, b.data.groups);
    expect(a.data.groups.toSet(), {'Một', 'Hai'});
  });

  test('kho khác trên cùng tài khoản: từ chối, không ghi gì', () async {
    final (a, _) = await _pair();
    final (other, _) = await VaultSession.create(passphrase: _pass, params: _fast);
    a.store.written.clear();
    await expectLater(_Device(a.store, other, 'c').sync(), throwsA(isA<CorruptVaultException>()));
    expect(a.store.written, isEmpty);
  });
}
