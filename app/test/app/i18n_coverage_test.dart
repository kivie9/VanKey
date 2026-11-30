import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/i18n_en.dart';

/// Mọi chuỗi viết thẳng trong `tr('...')` ở `lib/`, kèm nơi xuất hiện đầu tiên.
///
/// Chỉ bắt chuỗi một dòng, không nối chuỗi, không chèn `$`: đó là cách app đang viết. Lời gọi `tr(biến)` bị bỏ qua.
Map<String, String> _literalTrCalls() {
  final single = RegExp(r"""\btr\(\s*'((?:[^'\\\n]|\\.)*)'\s*[,)]""");
  final double = RegExp(r'''\btr\(\s*"((?:[^"\\\n]|\\.)*)"\s*[,)]''');
  final found = <String, String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    final src = f.readAsStringSync();
    for (final re in [single, double]) {
      for (final m in re.allMatches(src)) {
        final lineStart = src.lastIndexOf('\n', m.start) + 1;
        if (src.substring(lineStart, m.start).trimLeft().startsWith('//')) continue; // ví dụ trong chú thích
        final line = src.substring(0, m.start).split('\n').length;
        found.putIfAbsent(_unescape(m.group(1)!), () => '${f.path}:$line');
      }
    }
  }
  return found;
}

String _unescape(String s) => s.replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m.group(1)!) {
      'n' => '\n',
      't' => '\t',
      final c => c,
    });

void main() {
  test('mọi chuỗi trong tr() đều có bản dịch tiếng Anh', () {
    final calls = _literalTrCalls();
    expect(calls.length, greaterThan(200), reason: 'không tìm thấy lời gọi tr(): chạy test từ thư mục app/');
    final missing = [
      for (final e in calls.entries)
        if (!enStrings.containsKey(e.key)) '${e.value}  ${e.key}',
    ];
    expect(missing, isEmpty, reason: 'Thêm bản dịch vào lib/app/i18n_en.dart:\n${missing.join('\n')}');
  });

  test('không còn bản dịch thừa (chuỗi gốc đã bị sửa hoặc xóa khỏi code)', () {
    final calls = _literalTrCalls();
    final src = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !f.path.endsWith('i18n_en.dart')) f.readAsStringSync(),
    ].join('\n');
    // Khóa có thể được tra qua biến (tr(label)); chỉ coi là thừa khi chuỗi không xuất hiện ở đâu trong code.
    final unused = [
      for (final k in enStrings.keys)
        if (!calls.containsKey(k) && !src.contains(k.replaceAll("'", r"\'")) && !src.contains(k)) k,
    ];
    expect(unused, isEmpty, reason: 'Bản dịch không còn dùng, xóa khỏi i18n_en.dart:\n${unused.join('\n')}');
  });
}
