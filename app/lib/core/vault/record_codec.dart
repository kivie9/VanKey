import 'dart:convert';
import 'dart:typed_data';

import '../crypto/aead.dart';
import '../crypto/csprng.dart';
import '../crypto/kdf.dart';
import '../errors.dart';
import 'models.dart';

/// Mã hóa **một bản ghi** của đồng bộ theo từng mục (`docs/technical/sync.md` mục 2).
///
/// Bản mã: `nonce(24) || bản mã || tag(16)`. Khóa dẫn xuất riêng từ vault key. AAD gắn bản ghi vào đúng kho,
/// đúng id và đúng đời khóa, nên máy chủ không tráo được nội dung giữa hai dòng hay hai kho.
abstract final class RecordCodec {
  static const keyInfo = 'vankey/record/v1';

  /// Cùng khuôn bản mã, khóa riêng: lịch sử mở khóa (`unlock_log.dart`).
  static const unlockInfo = 'vankey/unlock/v1';

  /// Đệm bản rõ đến bội số của khối này (giảm lộ kích thước).
  static const paddingBlock = 512;

  static Future<Uint8List> deriveKey(Uint8List vaultKey, {String info = keyInfo}) =>
      const Kdf().hkdfSha256(ikm: vaultKey, salt: Uint8List(0), info: Uint8List.fromList(utf8.encode(info)));

  static Uint8List _aad(String info, String vaultId, String recordId, int keyEpoch) =>
      Uint8List.fromList(utf8.encode('$info|$vaultId|$recordId|$keyEpoch'));

  static Future<Uint8List> seal({
    required Uint8List recordKey,
    required String vaultId,
    required String recordId,
    required int keyEpoch,
    required Map<String, dynamic> content,
    String info = keyInfo,
    RandomSource? random,
  }) async {
    final plain = utf8.encode(jsonEncode(content));
    final size = ((plain.length + paddingBlock - 1) ~/ paddingBlock) * paddingBlock;
    final padded = Uint8List(size)..fillRange(0, size, 0x20);
    padded.setRange(0, plain.length, plain);
    final nonce = (random ?? Csprng()).bytes(Aead.nonceLength);
    final sealed = await Aead.seal(key: recordKey, nonce: nonce, plaintext: padded, aad: _aad(info, vaultId, recordId, keyEpoch));
    return (BytesBuilder()
          ..add(nonce)
          ..add(sealed))
        .toBytes();
  }

  /// Sai khóa, sai id hoặc bản mã bị sửa → [AuthenticationFailedException].
  static Future<Map<String, dynamic>> open({
    required Uint8List recordKey,
    required String vaultId,
    required String recordId,
    required int keyEpoch,
    required Uint8List blob,
    String info = keyInfo,
  }) async {
    if (blob.length < Aead.nonceLength + Aead.tagLength) throw const CorruptVaultException('bản ghi quá ngắn');
    final plain = await Aead.open(
      key: recordKey,
      nonce: Uint8List.sublistView(blob, 0, Aead.nonceLength),
      sealed: Uint8List.sublistView(blob, Aead.nonceLength),
      aad: _aad(info, vaultId, recordId, keyEpoch),
    );
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(plain));
    } on FormatException {
      throw const CorruptVaultException('bản ghi không phải JSON hợp lệ');
    }
    if (decoded is! Map<String, dynamic>) throw const CorruptVaultException('bản ghi sai cấu trúc');
    return decoded;
  }
}

/// Kho tách thành bản ghi và ghép lại. Mỗi bản ghi có đúng một trong ba dạng:
/// `{"item": ...}`, `{"tombstone": ...}`, hoặc `{"meta": ...}` (id [metaId]).
abstract final class VaultRecords {
  static const metaId = 'meta';

  static Map<String, Map<String, dynamic>> split(VaultData d) {
    final out = <String, Map<String, dynamic>>{};
    for (final t in d.tombstones) {
      out[t.id] = {'tombstone': t.toJson()};
    }
    for (final i in d.items) {
      final dead = out[i.id]?['tombstone'];
      // Có cả mục lẫn dấu xóa cho một id: giữ cái mới hơn (cùng quy tắc với merge).
      if (dead == null || i.version.compareTo(Tombstone.fromJson(dead as Map<String, dynamic>).version) >= 0) {
        out[i.id] = {'item': i.toJson()};
      }
    }
    out[metaId] = {
      'meta': {...d.extra, 'schema': d.schema, 'groups': d.groups},
    };
    return out;
  }

  /// Kiểm tra bản ghi vừa giải mã đúng dạng và đúng id.
  static void check(String recordId, Map<String, dynamic> content) {
    final Object? body;
    if (recordId == metaId) {
      body = content['meta'];
      if (body is! Map<String, dynamic>) throw const CorruptVaultException('bản ghi chung sai cấu trúc');
      return;
    }
    body = content['item'] ?? content['tombstone'];
    if (body is! Map<String, dynamic> || body['id'] != recordId) {
      throw const CorruptVaultException('bản ghi không khớp id');
    }
  }

  static VaultData join(Map<String, Map<String, dynamic>> records) {
    final meta = records[metaId]?['meta'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final ids = records.keys.where((k) => k != metaId).toList()..sort();
    return VaultData.fromJson({
      ...meta,
      'items': [
        for (final id in ids)
          if (records[id]!['item'] != null) records[id]!['item'],
      ],
      'tombstones': [
        for (final id in ids)
          if (records[id]!['tombstone'] != null) records[id]!['tombstone'],
      ],
    });
  }
}
