// Khóa kho (close) trong lúc một thao tác mã hóa đang chạy dở không được làm hỏng kết quả: close xóa trắng vault key,
// nên thao tác nào đọc thẳng khóa đó sẽ mã hóa bằng khóa rỗng và để lại file không mở được.
import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/core/crypto/kdf.dart';
import 'package:vankey/core/crypto/recovery_key.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/vault/vault_session.dart';

const _fast = Argon2Params(opslimit: 2, memlimitBytes: 32 * 1024 * 1024);
const _pass = 'mat-khau-kho-du-dai';
final _payload = {'schema': 1, 'groups': List.generate(2000, (i) => 'thẻ $i')};

Future<(VaultSession, RecoveryKey)> _new() => VaultSession.create(passphrase: _pass, params: _fast, initialPayload: _payload);

void main() {
  test('save rồi close ngay: file vẫn mở được', () async {
    final (s, _) = await _new();
    final saving = s.save();
    s.close();
    final opened = await VaultSession.openWithPassphrase(await saving, _pass);
    expect(opened.payload['groups'], hasLength(2000));
  });

  test('ảnh chụp đồng bộ và bản ghi: close giữa chừng thì hoặc đúng, hoặc báo lỗi; không bao giờ mã hóa bằng khóa rỗng', () async {
    for (final op in <Future<void> Function(VaultSession, VaultSession)>[
      (s, check) async {
        final f = s.encryptSnapshot(_payload);
        s.close();
        expect((await check.decryptRemote(await f)).$2['groups'], hasLength(2000));
      },
      (s, check) async {
        await s.sealRecord('truoc', {'a': 0}, 1); // khóa dẫn xuất đã được nhớ
        final f = s.sealRecord('x', {'a': 1}, 1);
        s.close();
        try {
          expect(await check.openRecord('x', await f, 1), {'a': 1});
        } on InvalidInputException {
          // phiên đóng trước khi kịp mã hóa
        }
      },
    ]) {
      final (s, _) = await _new();
      final copy = await VaultSession.openWithPassphrase(await s.save(), _pass);
      await op(s, copy);
    }
  });

  test('đổi mật khẩu và tạo mã khôi phục rồi close ngay: khe khóa mới vẫn bọc đúng vault key', () async {
    final (a, _) = await _new();
    final changing = a.changePassphrase('mat-khau-moi-du-dai', params: _fast);
    await Future<void>.delayed(Duration.zero);
    final bytesAfter = changing.then((_) => a.save());
    expect((await VaultSession.openWithPassphrase(await bytesAfter, 'mat-khau-moi-du-dai')).payload['groups'], hasLength(2000));

    final (b, _) = await _new();
    final regen = b.regenerateRecoveryKey();
    final saved = regen.then((key) async => (key, await b.save()));
    final (key, bytes) = await saved;
    b.close();
    expect((await VaultSession.openWithRecoveryKey(bytes, key)).payload['groups'], hasLength(2000));
  });
}
