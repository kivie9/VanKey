// Xác thực khe khóa: khe lấy từ máy chủ chỉ được nhận khi do người có vault key tạo ra.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/vault/slots_mac.dart';
import 'package:vankey/core/vault/vault_file.dart';
import 'package:vankey/core/vault/vault_session.dart';

import '../../helpers/helpers.dart';

const _fast = Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024);
const _pass = 'mat-khau-kho-du-dai';
const _next = 'mat-khau-moi-du-dai';

Map<String, dynamic> _copy(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

/// Kẻ chỉ có token: làm hỏng phần khóa đã bọc.
Map<String, dynamic> _corrupt(Map<String, dynamic> header, {int bump = 100, String? type}) {
  final h = _copy(header);
  h['slotsRev'] = ((h['slotsRev'] as int?) ?? 0) + bump;
  for (final slot in h['keyslots'] as List) {
    if (type != null && (slot as Map<String, dynamic>)['type'] != type) continue;
    final wrap = (slot as Map<String, dynamic>)['wrap'] as Map<String, dynamic>;
    wrap['ct'] = base64.encode(List<int>.filled(base64.decode(wrap['ct'] as String).length, 7));
  }
  return h;
}

/// Hai phiên của cùng một kho: máy A (tạo) và máy B (mở từ header máy chủ).
Future<(VaultSession, VaultSession)> _pair() async {
  final (a, _) = await VaultSession.create(passphrase: _pass, params: _fast, random: SeededRandom(7));
  final b = await VaultSession.openHeaderWithPassphrase(_copy(a.serverHeaderJson), _pass);
  return (a, b);
}

VaultHeader _h(Map<String, dynamic> j) => VaultHeader.fromJson(j);

void main() {
  test('kho mới có slotsMac đúng; đổi mật khẩu và mã khôi phục ký lại', () async {
    final (a, _) = await _pair();
    expect(await a.checkSlots(a.header), SlotsTrust.valid);
    final first = a.header.extra[SlotsMac.field];
    await a.changePassphrase(_next, params: _fast);
    expect(await a.checkSlots(a.header), SlotsTrust.valid);
    expect(a.header.extra[SlotsMac.field], isNot(first));
    await a.regenerateRecoveryKey();
    expect(await a.checkSlots(a.header), SlotsTrust.valid);
  });

  test('dạng chuẩn không phụ thuộc thứ tự khe và thứ tự khóa JSON', () async {
    final (a, _) = await _pair();
    final h = _copy(a.serverHeaderJson);
    h['keyslots'] = [
      for (final s in (h['keyslots'] as List).reversed)
        {for (final k in (s as Map<String, dynamic>).keys.toList().reversed) k: s[k]},
    ];
    expect(SlotsMac.canonical(_h(h)), SlotsMac.canonical(a.header));
    expect(await a.checkSlots(_h(h)), SlotsTrust.valid);
  });

  test('vector cố định cho canonical', () {
    final header = _h({
      'vaultId': 'v1',
      'revision': 1,
      'updatedAt': '2026-01-01T00:00:00.000Z',
      'cipher': VaultHeader.cipherName,
      'slotsRev': 3,
      'keyslots': [
        {'type': 'zeta', 'id': 'b', 'x': 1},
        {'id': 'a', 'type': 'alpha', 'nested': {'b': 2, 'a': 1}},
      ],
    });
    expect(SlotsMac.canonical(header), '[{"id":"a","nested":{"a":1,"b":2},"type":"alpha"},{"id":"b","type":"zeta","x":1}]');
  });

  test('khe hỏng với slotsRev cao hơn: không nhận, dù MAC cũ còn đó hay đã bị bỏ', () async {
    final (a, b) = await _pair();
    for (final bad in [
      _corrupt(a.serverHeaderJson),
      _corrupt(a.serverHeaderJson)..remove(SlotsMac.field),
      _corrupt(a.serverHeaderJson)..[SlotsMac.field] = base64.encode(List<int>.filled(32, 1)),
      _corrupt(a.serverHeaderJson, bump: 0),
    ]) {
      final before = SlotsMac.canonical(b.header);
      expect(await b.adoptSlotsFrom(_h(bad)), SlotsSync.untrusted);
      expect(SlotsMac.canonical(b.header), before);
    }
  });

  test('phát lại header cũ được tăng slotsRev: bị từ chối; giữ nguyên số cũ: bị ghi đè', () async {
    final (a, b) = await _pair();
    final old = _copy(a.serverHeaderJson);
    await a.changePassphrase(_next, params: _fast);
    expect(await b.adoptSlotsFrom(a.header), SlotsSync.adopted);
    expect(await b.adoptSlotsFrom(_h(_copy(old)..['slotsRev'] = 99)), SlotsSync.untrusted);
    expect(await b.adoptSlotsFrom(_h(old)), SlotsSync.push);
  });

  test('đổi mật khẩu hợp lệ sang được máy khác', () async {
    final (a, b) = await _pair();
    await a.changePassphrase(_next, params: _fast);
    expect(await b.adoptSlotsFrom(_h(_copy(a.serverHeaderJson))), SlotsSync.adopted);
    expect(await b.checkSlots(b.header), SlotsTrust.valid);
    expect((await VaultSession.openWithPassphrase(await b.save(), _next)).vaultId, a.vaultId);
  });

  test('bản trên máy chủ cũ hơn và chưa có MAC: vẫn đẩy khe mới lên', () async {
    final (a, _) = await _pair();
    final legacy = _copy(a.serverHeaderJson)..remove(SlotsMac.field);
    await a.changePassphrase(_next, params: _fast);
    expect(await a.adoptSlotsFrom(_h(legacy)), SlotsSync.push);
  });

  test('máy chủ chưa có MAC: máy có file kho đẩy bản đã ký lên một lần, rồi thôi', () async {
    final (a, _) = await _pair();
    final legacy = _copy(a.serverHeaderJson)..remove(SlotsMac.field);
    expect(await a.adoptSlotsFrom(_h(legacy)), SlotsSync.push);
    expect(await a.adoptSlotsFrom(_h(_copy(a.serverHeaderJson))), SlotsSync.unchanged);
  });

  test('mở từ header không có MAC: không tự ký, kể cả sau khi lưu và mở lại', () async {
    final (a, _) = await _pair();
    final legacy = _copy(a.serverHeaderJson)..remove(SlotsMac.field);
    final b = await VaultSession.openHeaderWithPassphrase(legacy, _pass);
    expect(await b.checkSlots(b.header), SlotsTrust.missing);
    expect(b.serverHeaderJson.containsKey(SlotsMac.unverifiedField), isFalse);
    final reopened = await VaultSession.openWithPassphrase(await b.save(), _pass);
    expect(await reopened.checkSlots(reopened.header), SlotsTrust.missing);
    expect(await reopened.adoptSlotsFrom(_h(legacy)), SlotsSync.unchanged);
    // Máy khác đã ký đúng các khe đó thì nhận MAC.
    expect(await reopened.adoptSlotsFrom(_h(_copy(a.serverHeaderJson))), SlotsSync.adopted);
    expect(await reopened.checkSlots(reopened.header), SlotsTrust.valid);
  });

  test('mở từ header có MAC sai: từ chối', () async {
    final (a, _) = await _pair();
    await expectLater(
      VaultSession.openHeaderWithPassphrase(_corrupt(a.serverHeaderJson, type: 'recovery'), _pass),
      throwsA(isA<UntrustedSlotsException>()),
    );
  });

  test('file kho cũ chưa có MAC hoặc MAC cũ được ký lại khi mở', () async {
    final (a, _) = await _pair();
    final legacy = _copy(a.serverHeaderJson)..remove(SlotsMac.field);
    final b = await VaultSession.openHeaderWithPassphrase(legacy, _pass);
    final bytes = await b.save();
    // Bỏ đánh dấu như một file do bản app cũ ghi ra.
    final parsed = VaultFileCodec.parse(bytes);
    final plain = VaultHeader.fromJson(_copy(parsed.header.toJson())..remove(SlotsMac.unverifiedField));
    final key = a.exportKey();
    final old = await VaultFileCodec.encode(header: plain, vaultKey: key, payload: <String, dynamic>{});
    final opened = await VaultSession.openWithKey(old, key);
    expect(await opened.checkSlots(opened.header), SlotsTrust.valid);
  });

  test('sửa từ máy này: số phiên bản vượt bản trên máy chủ để máy khác nhận', () async {
    final (a, b) = await _pair();
    final bad = _corrupt(a.serverHeaderJson, bump: 50);
    await a.changePassphrase(_next, params: _fast);
    await a.outrankSlots(bad['slotsRev'] as int);
    expect(a.slotsRev, greaterThan(bad['slotsRev'] as int));
    expect(await b.adoptSlotsFrom(_h(_copy(a.serverHeaderJson))), SlotsSync.adopted);
  });
}
