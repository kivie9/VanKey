import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Chặn các kiểu viết thẳng giá trị đã có chỗ chung (constants.dart, theme.dart, format.dart, common.dart).
/// Gặp lỗi ở đây: dùng hằng số/hàm chung thay vì thêm file vào danh sách miễn trừ.
void main() {
  final files = {
    for (final f in Directory('lib/app').listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.dart')) f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
  };

  List<String> offenders(RegExp re, {Set<String> allow = const {}}) => [
        for (final e in files.entries)
          if (!allow.any(e.key.endsWith))
            for (final (i, line) in e.value.split('\n').indexed)
              if (re.hasMatch(line) && !line.trimLeft().startsWith('//')) '${e.key}:${i + 1}  ${line.trim()}',
      ];

  test('đọc được mã nguồn', () => expect(files.length, greaterThan(50), reason: 'chạy test từ thư mục app/'));

  test('màu lấy từ theme (AppColors / colorScheme), không viết thẳng', () {
    // Các file được phép: định nghĩa theme, màu thương hiệu, bảng màu thẻ, hình vẽ minh họa, ô logo, logo app.
    const allow = {'theme.dart', 'brand.dart', 'widgets/tag_badge.dart', 'widgets/auth_shell.dart', 'widgets/common.dart', 'widgets/ui.dart'};
    expect(offenders(RegExp(r'Color\(0x|Colors\.(red|orange|amber|green|blue|grey|yellow)\b'), allow: allow), isEmpty);
  });

  test('thời gian chờ nằm trong Timing (constants.dart)', () {
    expect(offenders(RegExp(r'Duration\((milliseconds|seconds|minutes|hours|days): \d'), allow: {'constants.dart', 'demo_data.dart'}), isEmpty);
  });

  test('khoảng cách dùng Gap thay vì số 4/8/12/16/24/32', () {
    final re = RegExp(r'SizedBox\((height|width): (4|8|12|16|24|32)(\.0)?\)|EdgeInsets[^;]*[(:,] ?(4|8|12|16|24|32)(\.0)?[,)]');
    expect(offenders(re, allow: {'theme.dart'}), isEmpty);
  });

  test('ngày giờ định dạng qua format.dart', () {
    expect(offenders(RegExp(r"toLocal\(\)\.toString\(\)|padLeft\(2, '0'\)"), allow: {'format.dart', 'demo_data.dart'}), isEmpty);
  });

  test('thông báo một dòng dùng showMessage', () {
    expect(offenders(RegExp(r'showSnackBar\(SnackBar\(content: Text\([^)]*\)\)\)'), allow: {'widgets/common.dart'}), isEmpty);
  });

  test('tên app và mã ngôn ngữ/giao diện dùng hằng số', () {
    expect(offenders(RegExp(r"'VanKey'"), allow: {'constants.dart', 'i18n_en.dart'}), isEmpty);
    expect(offenders(RegExp(r"== '(vi|en|light|dark|system)'"), allow: {'constants.dart'}), isEmpty);
  });
}
