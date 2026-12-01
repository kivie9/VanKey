// Thông báo lỗi đến từ máy chủ và lõi được viết bằng tiếng Việt: giao diện tiếng Anh phải dịch được tất cả.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/constants.dart';
import 'package:vankey/app/error_text.dart';
import 'package:vankey/app/i18n.dart';

/// Chữ chỉ tiếng Việt mới có.
final _vietnamese = RegExp('[ăâđêôơưàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ]', caseSensitive: false);

/// Thay phần chèn (`${x}`, `$x`) bằng một số để có một thông báo cụ thể.
String _sample(String s) => s.replaceAll(RegExp(r'\$\{[^}]*\}|\$[A-Za-z_]\w*'), '7');

Iterable<String> _serverMessages() sync* {
  final call = RegExp(r'''\berr\(\d+,\s*[^,]+,\s*(?:'([^'\n]*)'|`([^`\n]*)`)''');
  for (final f in Directory('../server/src').listSync(recursive: true).whereType<File>()) {
    for (final m in call.allMatches(f.readAsStringSync())) {
      yield _sample(m.group(1) ?? m.group(2)!);
    }
  }
}

Iterable<String> _coreMessages() sync* {
  // Chỉ các thông báo cố định hoặc chèn giá trị đơn giản; chuỗi lồng điều kiện được kiểm riêng ở dưới.
  final call = RegExp(r"(?:Exception\(|\[super\.message = )'((?:[^'\\\n]|\\.)*)'\s*[\)\]]");
  for (final f in Directory('lib/core').listSync(recursive: true).whereType<File>()) {
    for (final m in call.allMatches(f.readAsStringSync())) {
      final s = m.group(1)!;
      if (s.contains("message.isEmpty") || s.contains('?')) continue;
      yield _sample(s);
    }
  }
}

void main() {
  setUp(() => Lang.set(LangCode.en));
  tearDown(() => Lang.set(LangCode.vi));

  test('mọi thông báo của máy chủ và lõi có bản tiếng Anh', () {
    final all = {..._serverMessages(), ..._coreMessages()};
    expect(all.length, greaterThan(100), reason: 'không đọc được mã nguồn: chạy test từ thư mục app/');
    final missing = [for (final s in all) if (errorText(s) == s && _vietnamese.hasMatch(s) || _vietnamese.hasMatch(errorText(s))) s];
    expect(missing, isEmpty, reason: 'Thêm bản dịch vào lib/app/error_text.dart:\n${missing.join('\n')}');
  });

  test('phần chèn được giữ nguyên, thông báo lồng nhau được dịch cả hai phần', () {
    expect(errorText('Quá nhiều lần thử. Thử lại sau 45 giây.'), 'Too many attempts. Try again in 45 seconds.');
    expect(errorText('máy chủ lỗi (503)'), 'server error (503)');
    expect(errorText('máy chủ từ chối (400): Mục quá lớn'), 'the server refused (400): The item is too large');
    expect(errorText('Máy chủ trả về lỗi 418'), 'The server returned error 418');
  });

  test('tiếng Việt giữ nguyên; thông báo lạ không bị làm hỏng', () {
    expect(errorText('Something else'), 'Something else');
    Lang.set(LangCode.vi);
    expect(errorText('Tên đăng nhập đã được dùng'), 'Tên đăng nhập đã được dùng');
  });
}
