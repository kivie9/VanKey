// Lịch sử mở khóa tách khỏi kho: gộp theo id, file riêng đã mã hóa, gửi phần mới và nhận của máy khác.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/unlock_history_store.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/sync/record_sync.dart';
import 'package:vankey/core/sync/sync_provider.dart';
import 'package:vankey/core/sync/sync_service.dart';
import 'package:vankey/core/sync/unlock_remote.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/record_codec.dart';
import 'package:vankey/core/vault/unlock_log.dart';
import 'package:vankey/core/vault/vault_session.dart';

const _fast = Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024);

UnlockEvent _event(String id, int second, {String device = 'a', bool ok = true}) => UnlockEvent(
    id: id, at: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)), deviceId: device, deviceName: device, method: UnlockMethod.password, ok: ok);

List<String> _ids(Iterable<UnlockEvent> events) => [for (final e in events) e.id];

class _Remote implements UnlockRemote {
  final Map<String, Uint8List> rows = {};
  final List<int> pushes = [];
  bool offline = false;

  @override
  Future<void> pushUnlockEvents(List<SealedUnlockEvent> events) async {
    if (offline) throw const SyncNetworkException('offline');
    expect(events.length, lessThanOrEqualTo(UnlockRemote.maxPush));
    pushes.add(events.length);
    for (final e in events) {
      rows.putIfAbsent(e.id, () => e.blob);
    }
  }

  @override
  Future<List<SealedUnlockEvent>> fetchUnlockEvents() async {
    if (offline) throw const SyncNetworkException('offline');
    return [for (final e in rows.entries) SealedUnlockEvent(e.key, e.value)];
  }
}

void main() {
  late Directory dir;
  late VaultSession session;

  setUpAll(() async => session = (await VaultSession.create(passphrase: 'mat-khau-kho-du-dai', params: _fast)).$1);
  setUp(() => dir = Directory.systemTemp.createTempSync('vk_ulog_'));
  tearDown(() => dir.deleteSync(recursive: true));

  UnlockHistoryStore store(String name) => UnlockHistoryStore(File('${dir.path}${Platform.pathSeparator}$name.bin'));

  test('mới nhất trước, không trùng id, giữ số dòng giới hạn; dòng chưa gửi bị cắt thì không còn chờ gửi', () {
    var h = const UnlockHistory().record([_event('1', 1), _event('3', 3), _event('2', 2)]);
    h = h.record([_event('3', 3)]);
    expect(_ids(h.events), ['3', '2', '1']);
    expect(h.unsent, {'1', '2', '3'});
    h = h.markSent(['2']);
    expect(h.unsent, {'1', '3'});
    final full = h.addRemote([for (var i = 0; i < UnlockHistory.maxEvents; i++) _event('r$i', 10 + i)]);
    expect(full.events, hasLength(UnlockHistory.maxEvents));
    expect(full.unsent, isEmpty);
    expect(_ids(UnlockHistory.fromJson(jsonDecode(jsonEncode(h.toJson())) as Map<String, dynamic>).events), _ids(h.events));
  });

  test('file trên máy được mã hóa và đọc lại được; file hỏng thì bắt đầu lại', () async {
    final a = store('a');
    expect(await a.record(session, [_event('e1', 1, device: 'may-bi-mat')]), isTrue);
    expect(latin1.decode(await a.file.readAsBytes()), isNot(contains('may-bi-mat')));

    final again = store('a');
    await again.record(session, [_event('e2', 2)]);
    expect(_ids(again.events), ['e2', 'e1']);

    await a.file.writeAsBytes([1, 2, 3]);
    final broken = store('a');
    await broken.record(session, [_event('e3', 3)]);
    expect(_ids(broken.events), ['e3']);
  });

  test('chỉ gửi phần chưa gửi, chia lô; mất mạng thì giữ lại; máy khác tải về đủ', () async {
    final remote = _Remote()..offline = true;
    final a = store('a');
    await a.record(session, [for (var i = 0; i < UnlockRemote.maxPush + 3; i++) _event('a$i', i)]);
    await expectLater(a.push(session, remote), throwsA(isA<SyncNetworkException>()));
    expect(a.hasUnsent, isTrue);

    remote.offline = false;
    await a.push(session, remote);
    expect(remote.pushes, [UnlockRemote.maxPush, 3]);
    expect(a.hasUnsent, isFalse);
    await a.push(session, remote);
    expect(remote.pushes, hasLength(2), reason: 'không còn gì thì không gọi máy chủ');

    final b = store('b');
    await b.record(session, [_event('b0', 100, device: 'b')]);
    await b.refresh(session, remote);
    expect(b.events, hasLength(UnlockRemote.maxPush + 4));
    expect(b.events.first.id, 'b0');
    await a.refresh(session, remote);
    expect(_ids(a.events), _ids(b.events));
  });

  test('dòng trên máy chủ bị tráo id hoặc sửa thì bị bỏ, dòng khác vẫn đọc được', () async {
    final remote = _Remote();
    final a = store('a');
    await a.record(session, [_event('tot', 1), _event('trao', 2)]);
    await a.push(session, remote);
    remote.rows['gia'] = remote.rows.remove('trao')!; // AAD gắn bản mã vào id
    final b = store('b');
    await b.refresh(session, remote);
    expect(_ids(b.events), ['tot']);
  });

  test('khóa của lịch sử khác khóa bản ghi kho; lịch sử không mở được bản ghi và ngược lại', () async {
    final event = await session.sealUnlockEvent('x', {'a': 1});
    await expectLater(session.openRecord('x', event, 0), throwsA(isA<AuthenticationFailedException>()));
    final record = await session.sealRecord('x', {'a': 1}, 0);
    await expectLater(session.openUnlockEvent('x', record), throwsA(isA<AuthenticationFailedException>()));
  });

  test('xóa kho thì xóa cả file lịch sử', () async {
    final a = store('a');
    await a.record(session, [_event('e1', 1)]);
    await a.delete();
    expect(await a.file.exists(), isFalse);
    expect(a.events, isEmpty);
  });

  test('khóa unlockLog cũ trong kho bị bỏ, và dòng meta trên máy chủ được ghi lại cho sạch đúng một lần', () async {
    expect(VaultData.fromJson({'unlockLog': [1], 'tuongLai': 2}).extra, {'tuongLai': 2});

    final server = FakeRecordStore();
    final first = await RecordSyncService(server).sync(session: session, local: const VaultData(groups: ['Dev']));
    // Bản app trước đã ghi lịch sử vào dòng meta.
    final info = server.info!;
    await server.push(info.keyEpoch, [
      RecordChange(
        id: VaultRecords.metaId,
        expectedRev: server.records[VaultRecords.metaId]!.rev,
        blob: await session.sealRecord(VaultRecords.metaId, {'meta': {'schema': 1, 'groups': ['Dev'], 'unlockLog': [{'at': 'x'}]}}, info.keyEpoch),
      ),
    ]);
    Future<SyncOutcome> sync(SyncState state) => RecordSyncService(server).sync(session: session, local: first.data, state: state);
    final cleaned = await sync(first.state);
    final meta = await session.openRecord(VaultRecords.metaId, server.records[VaultRecords.metaId]!.blob, info.keyEpoch);
    expect((meta['meta'] as Map).containsKey('unlockLog'), isFalse);
    final writes = server.written.length;
    await sync(cleaned.state);
    expect(server.written.length, writes);
  });
}
