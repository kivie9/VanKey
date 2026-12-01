import 'dart:io';
import 'dart:typed_data';

import '../core/vault/merge.dart';
import '../core/vault/models.dart';
import '../core/vault/vault_session.dart';

/// Các xung đột đang chờ người dùng chọn, lưu trên máy (`conflicts.bin`). Bản thua chỉ còn ở đây nên danh sách phải
/// sống qua lần đồng bộ sau, khóa app và khởi động lại.
///
/// Chứa mục đầy đủ (cả mật khẩu) nên được mã hóa bằng khóa kho, và không giữ bản `.bak` để mục đã xử lý hay đã xóa
/// vĩnh viễn không nằm lại trên đĩa.
final class ConflictStore {
  ConflictStore(this.file);

  final File file;

  Future<void> _queue = Future<void>.value();

  File get _tmp => File('${file.path}.tmp');

  /// Ghi đè bằng [conflicts]; rỗng thì xóa file. Các lần gọi chạy lần lượt theo thứ tự gọi.
  /// Ghi hỏng không ném lỗi: danh sách vẫn còn trong bộ nhớ và được ghi lại ở lần thay đổi sau.
  Future<void> save(VaultSession session, List<ItemConflict> conflicts) {
    final content = conflicts.isEmpty ? null : _encode(conflicts);
    return _queue = _queue.then((_) async {
      try {
        if (content == null) return await _remove();
        final Uint8List bytes = await session.encryptSnapshot(content);
        await _tmp.writeAsBytes(bytes, flush: true);
        await _tmp.rename(file.path);
      } on Object {
        // Xem lời giải thích ở trên.
      }
    });
  }

  /// Danh sách đã lưu; rỗng nếu chưa có, hỏng, hoặc thuộc kho khác.
  Future<List<ItemConflict>> load(VaultSession session) async {
    await _queue;
    try {
      if (!await file.exists()) return const [];
      final payload = (await session.decryptRemote(await file.readAsBytes())).$2;
      return [
        for (final raw in payload['conflicts'] as List) _decode(raw as Map<String, dynamic>),
      ];
    } on Object {
      return const [];
    }
  }

  /// Chờ các lần ghi đang dở. Gọi trước khi đóng phiên.
  Future<void> flush() => _queue;

  Future<void> delete() => _queue = _queue.then((_) async {
    try {
      await _remove();
    } on Object {
      // bỏ qua
    }
  });

  Future<void> _remove() async {
    for (final f in [file, _tmp]) {
      if (await f.exists()) await f.delete();
    }
  }

  static Map<String, dynamic> _encode(List<ItemConflict> conflicts) => {
    'conflicts': [
      for (final c in conflicts)
        {'local': c.local.toJson(), 'remote': c.remote.toJson(), 'localWon': c.localWon},
    ],
  };

  static ItemConflict _decode(Map<String, dynamic> j) {
    final local = Item.fromJson(j['local'] as Map<String, dynamic>);
    final remote = Item.fromJson(j['remote'] as Map<String, dynamic>);
    return ItemConflict(id: local.id, local: local, remote: remote, winner: j['localWon'] as bool ? local : remote);
  }
}
