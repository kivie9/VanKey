// Khôi phục từ file sao lưu .vkv: chỉ thêm vào kho đang dùng, không sửa hay xóa gì, chạy lại không tạo trùng.
import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/isolate_ops.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/vault/hlc.dart';
import 'package:vankey/core/vault/merge.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/restore.dart';
import 'package:vankey/core/vault/vault_session.dart';

final _clock = HlcClock(node: 'test');
const _suffix = '(bản sao lưu)';

Item _login(String title, [String password = 'p1']) =>
    Item.create(type: ItemType.login, title: title, clock: _clock, values: {'username': 'van', 'password': password}, group: 'Dev');

VaultData _vault(List<Item> items) => items.fold(const VaultData(), (d, i) => d.upsert(i));

RestoreResult _restore(VaultData current, VaultData backup, {String suffix = _suffix}) =>
    restoreBackup(current: current, backup: backup, clock: _clock, copySuffix: suffix, knownSuffixes: const [_suffix, '(from backup)']);

void main() {
  test('kho trống nhận lại đủ mục, giữ id và thẻ', () {
    final a = _login('GitHub'), b = _login('Email');
    final r = _restore(const VaultData(), _vault([a, b]));
    expect((r.added, r.copies, r.untrashed, r.skipped), (2, 0, 0, 0));
    expect(r.data.items.map((i) => i.id), unorderedEquals([a.id, b.id]));
    expect(r.data.groups, ['Dev']);
    expect(r.data.byId(a.id)!.password, 'p1');
  });

  test('mục đã có thì bỏ qua; mục đang dùng không bị sửa; mục mới hơn bản sao lưu được giữ nguyên', () {
    final a = _login('GitHub');
    final newer = _login('Mới thêm sau khi sao lưu');
    final r = _restore(_vault([a, newer]), _vault([a]));
    expect((r.changed, r.skipped), (0, 1));
    expect(r.data.items, [a, newer]);
  });

  test('cùng mục nhưng khác nội dung: giữ bản hiện tại, thêm bản trong file; chạy lại không tạo thêm', () {
    final old = _login('GitHub', 'cu');
    final now = old.changePassword('moi', clock: _clock);
    final first = _restore(_vault([now]), _vault([old]));
    expect((first.copies, first.added), (1, 0));
    expect(first.data.byId(old.id)!.password, 'moi');
    final copy = first.data.items.singleWhere((i) => i.id != old.id);
    expect((copy.title, copy.password), ('GitHub $_suffix', 'cu'));

    expect(_restore(first.data, _vault([old])).changed, 0);
    // Đổi ngôn ngữ rồi khôi phục lại vẫn nhận ra bản đã thêm.
    expect(_restore(first.data, _vault([old]), suffix: '(from backup)').changed, 0);
  });

  test('mục trong thùng rác được đưa ra lại; mục nằm trong thùng rác của file không được hồi sinh', () {
    final a = _login('GitHub');
    final trashed = a.moveToTrash(clock: _clock);
    final r = _restore(_vault([trashed]), _vault([a]));
    expect(r.untrashed, 1);
    expect(r.data.byId(a.id)!.inTrash, isFalse);

    final r2 = _restore(const VaultData(), _vault([trashed]));
    expect((r2.changed, r2.skipped), (0, 1));
  });

  test('mục đã xóa vĩnh viễn: thêm lại bằng id mới, đồng bộ với máy còn dấu xóa không làm mất nó; chạy lại không trùng', () {
    final a = _login('GitHub');
    final purged = _vault([a]).purge(a.id, clock: _clock);
    final r = _restore(purged, _vault([a]));
    expect(r.added, 1);
    final restored = r.data.items.single;
    expect(restored.id, isNot(a.id));
    expect(r.data.tombstones.map((t) => t.id), [a.id]);

    final merged = mergeVaults(local: r.data, remote: purged, base: purged).merged;
    expect(merged.items.map((i) => i.title), ['GitHub']);
    expect(_restore(r.data, _vault([a])).changed, 0);
  });

  test('trường lạ do bản app mới hơn ghi vẫn được giữ', () {
    final a = Item.fromJson({..._login('GitHub').toJson(), 'tuongLai': 42});
    expect(_restore(const VaultData(), _vault([a])).data.items.single.toJson()['tuongLai'], 42);
  });

  test('vòng đầy đủ: lưu file kho rồi mở lại bằng mật khẩu hoặc mã khôi phục; sai thì báo lỗi', () async {
    final data = _vault([_login('GitHub')]);
    const weakButValid = Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024);
    final (session, recovery) =
        await VaultSession.create(passphrase: 'mật khẩu sao lưu', params: weakButValid, initialPayload: data.toJson());
    final bytes = await session.save();
    session.close();

    for (final secret in ['mật khẩu sao lưu', recovery.formatted, recovery.formatted.toLowerCase()]) {
      final opened = VaultData.fromJson(await isoReadBackup(bytes, secret));
      expect(_restore(const VaultData(), opened).data.items.single.password, 'p1');
    }
    await expectLater(isoReadBackup(bytes, 'sai mật khẩu'), throwsA(isA<AuthenticationFailedException>()));
    await expectLater(isoReadBackup(bytes, 'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA'), throwsA(isA<AuthenticationFailedException>()));
    final broken = bytes.sublist(0, 40);
    await expectLater(isoReadBackup(broken, 'mật khẩu sao lưu'), throwsA(isA<CorruptVaultException>()));
  });
}
