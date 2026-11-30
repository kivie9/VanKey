// Lịch sử mở khóa: gộp là hợp của hai bên, đồng bộ giữa các máy không mất dòng, bản app cũ ghi đè cũng tự lành.
import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/sync/record_sync.dart';
import 'package:vankey/core/sync/sync_service.dart';
import 'package:vankey/core/vault/merge.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/record_codec.dart';
import 'package:vankey/core/vault/unlock_log.dart';
import 'package:vankey/core/vault/vault_session.dart';

UnlockEvent _event(String device, int second, {String method = UnlockMethod.password, bool ok = true}) =>
    UnlockEvent(at: DateTime.utc(2026, 1, 1, 0, 0, second), deviceId: device, deviceName: device, method: method, ok: ok);

VaultData _log(List<UnlockEvent> events) => UnlockLog.add(const VaultData(), events);

List<String> _ids(VaultData d) => [for (final e in UnlockLog.read(d)) '${e.deviceId}:${e.at.second}:${e.ok}'];

void main() {
  test('thêm và đọc: mới nhất trước, bỏ trùng, thời điểm lẻ vẫn đúng thứ tự', () {
    var d = _log([_event('a', 1), _event('a', 3), _event('a', 2, ok: false)]);
    d = UnlockLog.add(d, [_event('a', 3)]);
    expect(_ids(d), ['a:3:true', 'a:2:false', 'a:1:true']);

    final base = DateTime.utc(2026, 1, 1);
    final fine = _log([
      for (final us in [0, 1000, 1, 999999])
        UnlockEvent(at: base.add(Duration(microseconds: us)), deviceId: 'a', deviceName: 'a', method: 'password'),
    ]);
    expect([for (final e in UnlockLog.read(fine)) e.at.difference(base).inMicroseconds], [999999, 1000, 1, 0]);
  });

  test('giữ tối đa số dòng mỗi thiết bị và số thiết bị', () {
    final many = _log([for (var i = 0; i < UnlockLog.maxPerDevice + 5; i++) _event('a', i)]);
    expect(UnlockLog.read(many), hasLength(UnlockLog.maxPerDevice));
    expect(UnlockLog.read(many).last.at, DateTime.utc(2026, 1, 1, 0, 0, 5), reason: 'bỏ dòng cũ nhất');

    final devices = _log([for (var i = 0; i < UnlockLog.maxDevices + 3; i++) _event('d$i', i)]);
    expect({for (final e in UnlockLog.read(devices)) e.deviceId}, hasLength(UnlockLog.maxDevices));
    expect(UnlockLog.read(devices).map((e) => e.deviceId), isNot(contains('d0')));
  });

  test('gộp: hợp hai bên, không phụ thuộc thứ tự, không báo xung đột; dữ liệu hỏng bị bỏ qua', () {
    final a = _log([_event('a', 1)]), b = _log([_event('b', 2)]);
    final ab = mergeVaults(local: a, remote: b, base: const VaultData());
    final ba = mergeVaults(local: b, remote: a);
    expect(_ids(ab.merged), ['b:2:true', 'a:1:true']);
    expect(_ids(ba.merged), _ids(ab.merged));
    expect(ab.conflicts, isEmpty);
    expect(mergeVaults(local: const VaultData(), remote: const VaultData()).merged.extra, isEmpty);

    const broken = VaultData(extra: {UnlockLog.key: [1, 'x', {'at': 'a'}]});
    expect(UnlockLog.read(mergeVaults(local: broken, remote: a).merged), hasLength(1));
  });

  test('đồng bộ theo từng mục: hai máy nhận đủ lịch sử của nhau, rồi yên; bản bị ghi đè được gửi lại', () async {
    final store = FakeRecordStore();
    final (session, _) = await VaultSession.create(passphrase: 'mat-khau-kho-du-dai', params: const Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024));
    var a = _log([_event('a', 1)]), b = _log([_event('b', 2)]);
    var stateA = const SyncState(), stateB = const SyncState();
    Future<void> syncA() async {
      final o = await RecordSyncService(store).sync(session: session, local: a, state: stateA);
      a = o.data;
      stateA = o.state;
    }

    Future<void> syncB() async {
      final o = await RecordSyncService(store).sync(session: session, local: b, state: stateB);
      b = o.data;
      stateB = o.state;
    }

    await syncA();
    await syncB();
    await syncA();
    expect(_ids(a), ['b:2:true', 'a:1:true']);
    expect(_ids(b), _ids(a));
    final writes = store.written.length;
    await syncA();
    await syncB();
    expect(store.written.length, writes, reason: 'không còn gì khác thì không ghi nữa');

    // Bản app cũ: trường lạ của máy nó thắng, nên ghi đè lịch sử trên máy chủ bằng bản thiếu.
    final stale = VaultRecords.split(_log([_event('b', 2)]))[VaultRecords.metaId]!;
    final info = store.info!;
    await store.push(info.keyEpoch, [
      RecordChange(
        id: VaultRecords.metaId,
        expectedRev: store.records[VaultRecords.metaId]!.rev,
        blob: await session.sealRecord(VaultRecords.metaId, stale, info.keyEpoch),
      ),
    ]);
    await syncA();
    await syncB();
    expect(_ids(b), ['b:2:true', 'a:1:true']);
  });
}
