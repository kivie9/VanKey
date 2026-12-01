// Ghi kho khi file đích đang được mở (Windows từ chối đổi tên đè trong lúc đó).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/core/vault/vault_storage.dart';

void main() {
  test('file đích đang mở một lúc: vẫn ghi được sau khi được đóng', () async {
    final dir = Directory.systemTemp.createTempSync('vk_busy_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}vankey.vkv');
    await VaultStorage.writeAtomic(file, Uint8List.fromList([1, 2, 3]));

    final reader = await file.open();
    final closed = Future<void>.delayed(const Duration(milliseconds: 300), reader.close);
    await VaultStorage.writeAtomic(file, Uint8List.fromList([4, 5, 6]));
    await closed;

    expect(await file.readAsBytes(), [4, 5, 6]);
    expect(await VaultStorage.readBackup(file), [1, 2, 3]);
  });
}
