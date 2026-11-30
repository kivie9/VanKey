import 'dart:convert';

import '../crypto/csprng.dart';
import 'hlc.dart';
import 'models.dart';

/// Kết quả gộp một bản sao lưu vào kho đang dùng.
final class RestoreResult {
  const RestoreResult({required this.data, this.added = 0, this.copies = 0, this.untrashed = 0, this.skipped = 0});

  final VaultData data;

  /// Mục kho đang thiếu, đã thêm lại.
  final int added;

  /// Mục khác nội dung bản đang dùng: bản trong file được thêm thành một mục riêng.
  final int copies;

  /// Mục đang nằm trong thùng rác, đã đưa ra lại.
  final int untrashed;

  /// Mục không cần làm gì: đã có sẵn, hoặc nằm trong thùng rác của file sao lưu.
  final int skipped;

  int get changed => added + copies + untrashed;
}

/// Nội dung người dùng nhìn thấy của một mục, bỏ id, phiên bản, thời gian, thẻ và bộ đếm HOTP.
String _signature(Item i, {String? title}) {
  final totp = i.totp?.toJson()?..remove('counter');
  return jsonEncode([
    i.typeName,
    title ?? i.title,
    [for (final f in i.fields) if (f.value.isNotEmpty) [f.key, f.label, f.value]],
    totp,
  ]);
}

/// Gộp [backup] vào [current]. **Chỉ thêm**: không sửa, không xóa mục nào đang dùng.
///
/// - Mục kho đang thiếu được thêm lại (giữ id; mục đã bị xóa vĩnh viễn thì nhận id mới, để dấu xóa còn trên
///   máy khác không xóa nó lần nữa).
/// - Mục cùng id nhưng khác nội dung: giữ bản đang dùng, thêm bản trong file với tên có đuôi [copySuffix].
/// - Mục đang ở thùng rác mà trong file còn dùng: đưa ra khỏi thùng rác.
///
/// Gộp lại cùng một file lần nữa không tạo thêm mục. [knownSuffixes] là các đuôi từng dùng (ví dụ ở ngôn ngữ
/// khác) để vẫn nhận ra bản sao đã thêm lần trước.
RestoreResult restoreBackup({
  required VaultData current,
  required VaultData backup,
  required HlcClock clock,
  required String copySuffix,
  List<String> knownSuffixes = const [],
  DateTime? now,
  RandomSource? random,
}) {
  var out = current;
  var added = 0, copies = 0, untrashed = 0, skipped = 0;
  final purged = {for (final t in current.tombstones) t.id};
  final suffixes = {copySuffix, ...knownSuffixes};
  final handled = <String>{}; // id trong kho đã đưa ra khỏi thùng rác ở lượt này

  for (final b in backup.items) {
    if (b.inTrash) {
      skipped++;
      continue;
    }
    final sameId = current.byId(b.id);
    final wanted = {_signature(b), for (final s in suffixes) _signature(b, title: '${b.title} $s')};
    final matches = [
      if (sameId != null && wanted.contains(_signature(sameId))) sameId,
      for (final i in current.items)
        if (i.id != b.id && wanted.contains(_signature(i))) i,
    ];

    if (matches.isNotEmpty) {
      if (matches.every((i) => i.inTrash) && handled.add(matches.first.id)) {
        out = out.upsert(matches.first.restore(clock: clock, now: now));
        untrashed++;
      } else {
        skipped++;
      }
      continue;
    }

    final isCopy = sameId != null;
    final needsNewId = isCopy || purged.contains(b.id);
    out = out.upsert(Item.fromJson({
      ...b.toJson(),
      if (needsNewId) 'id': uuidV4(random),
      if (isCopy) 'title': '${b.title} $copySuffix',
      'hlc': clock.next().toString(),
    }));
    if (isCopy) {
      copies++;
    } else {
      added++;
    }
  }

  return RestoreResult(data: out, added: added, copies: copies, untrashed: untrashed, skipped: skipped);
}
