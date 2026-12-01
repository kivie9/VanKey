import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/constants.dart';
import 'package:vankey/core/sync/cloudflare_sync.dart';

/// App và máy chủ nằm chung repo: những giá trị app chép lại từ máy chủ phải còn khớp bản gốc.
void main() {
  final serverSrc = Directory('../server/src');

  test('mã lỗi app so khớp vẫn có trong server/src/errors.ts', () {
    final errors = File('${serverSrc.path}/errors.ts').readAsStringSync();
    for (final code in ApiErrorCode.all) {
      expect(errors, contains("'$code'"), reason: code);
    }
  }, skip: serverSrc.existsSync() ? false : 'không có thư mục server');

  test('quy tắc tên đăng nhập khớp USERNAME_RE của máy chủ', () {
    final handler = File('${serverSrc.path}/handler.ts').readAsStringSync();
    expect(handler, contains('const USERNAME_RE = /${AccountPolicy.usernamePattern}/;'));
    // Độ dài trong lời báo khớp với biểu thức: 1 ký tự đầu + {min-1, max-1}.
    expect(AccountPolicy.usernamePattern,
        contains('{${AccountPolicy.loginMinLength - 1},${AccountPolicy.usernameMaxLength - 1}}'));
    expect(handler, contains('export const NEW_USERNAME_MIN = ${AccountPolicy.usernameMinLength};'));
  }, skip: serverSrc.existsSync() ? false : 'không có thư mục server');

  test('tên tạo mới từ 6 ký tự; đăng nhập vẫn nhận tên 3 ký tự', () {
    expect(AccountPolicy.checkUsername('abcde', registering: true), isNull);
    expect(AccountPolicy.checkUsername(' ABCdef ', registering: true), 'abcdef');
    expect(AccountPolicy.checkUsername('abc', registering: false), 'abc');
    expect(AccountPolicy.checkUsername('ab', registering: false), isNull);
    expect(AccountPolicy.usernameFieldError('abcde', registering: true), contains('6'));
    expect(AccountPolicy.usernameFieldError('abcde', registering: false), isNull);
  });
}
