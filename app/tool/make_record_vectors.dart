// Tạo vector bản ghi cho đồng bộ theo từng mục (app/test/vectors/records-v2.json), để bản web (TypeScript) kiểm tra
// rằng nó đọc được đúng những gì lõi Dart mã hóa. Dùng lại kho mẫu trong web-v1.json.
//   dart run tool/make_record_vectors.dart
import 'dart:convert';
import 'dart:io';

import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/record_codec.dart';
import 'package:vankey/core/vault/unlock_log.dart';
import 'package:vankey/core/vault/vault_session.dart';

Future<void> main() async {
  final web = jsonDecode(File('test/vectors/web-v1.json').readAsStringSync()) as Map<String, dynamic>;
  final vault = web['vault'] as Map<String, dynamic>;
  final session = await VaultSession.openWithPassphrase(base64.decode(vault['fileB64'] as String), vault['passphraseNfd'] as String);
  const keyEpoch = 1;
  final records = VaultRecords.split(VaultData.fromJson(session.payload));
  const unlockId = 'su-kien-1';
  final unlock = UnlockEvent(id: unlockId, at: DateTime.utc(2026, 11, 30, 4, 0, 0, 123), deviceId: 'may-1', deviceName: 'Android', method: UnlockMethod.password, ok: false).toJson();
  final out = {
    'keyEpoch': keyEpoch,
    'header': session.header.toJson(),
    'unlockEvent': {'id': unlockId, 'blobB64': base64.encode(await session.sealUnlockEvent(unlockId, unlock)), 'content': unlock},
    'records': [
      for (final e in records.entries) {'id': e.key, 'blobB64': base64.encode(await session.sealRecord(e.key, e.value, keyEpoch)), 'content': e.value},
    ],
  };
  File('test/vectors/records-v2.json').writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(out)}\n');
  stdout.writeln('Đã ghi ${records.length} bản ghi vào test/vectors/records-v2.json');
}
