// Lời nhắc phòng quên: khi nào đến hạn, và giao diện không chặn người dùng.
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/constants.dart';
import 'package:vankey/app/screens/forgot_password_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/app/widgets/account_banners.dart';

const _passwordNotice = 'Lâu rồi bạn chưa nhập mật khẩu. Bấm để kiểm tra còn nhớ không.';
const _recoveryNotice = 'Bạn còn giữ recovery key không? Bấm để kiểm tra.';

void main() {
  final now = DateTime(2026, 6, 1);
  DateTime ago(int days) => now.subtract(Duration(days: days));

  test('đến hạn: mật khẩu sau 14 ngày, recovery key sau 90 ngày; chưa có mốc thì chưa nhắc', () {
    expect(PreventionPolicy.due({}, now), isNull);
    expect(PreventionPolicy.due({'password': ago(13), 'recovery': ago(89)}, now), isNull);
    expect(PreventionPolicy.due({'password': ago(14), 'recovery': ago(200)}, now), 'password');
    expect(PreventionPolicy.due({'password': ago(1), 'recovery': ago(90)}, now), 'recovery');
  });

  test('"Để sau" ẩn tới hết thời gian hoãn, và không che lời nhắc còn lại', () {
    final checks = {'password': ago(20), 'recovery': ago(100), 'passwordSnooze': now.add(const Duration(days: 1))};
    expect(PreventionPolicy.due(checks, now), 'recovery');
    expect(PreventionPolicy.due(checks, now.add(const Duration(days: 2))), 'password');
  });

  Future<VaultController> pump(WidgetTester tester, Widget Function(VaultController) child) async {
    final c = VaultController()..debugUnlock();
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child(c))));
    return c;
  }

  testWidgets('dải nhắc chỉ hiện khi đến hạn; mở hộp thoại có đủ ba lựa chọn', (tester) async {
    final c = await pump(tester, (c) => AccountBanners(controller: c));
    expect(find.text(_passwordNotice), findsNothing);

    c.debugChecks = {'password': DateTime.now().subtract(const Duration(days: 15)), 'recovery': DateTime.now()};
    await tester.pump();
    expect(find.text(_passwordNotice), findsOneWidget);
    expect(find.text(_recoveryNotice), findsNothing);

    await tester.tap(find.text(_passwordNotice));
    await tester.pumpAndSettle();
    expect(find.text('Để sau'), findsOneWidget);
    expect(find.text('Tôi quên mật khẩu'), findsOneWidget);
    expect(find.text('Kiểm tra'), findsOneWidget);
  });

  testWidgets('kho chỉ trên máy: màn quên mật khẩu cho đặt lại ngay, không nhắc tới chờ 48 giờ', (tester) async {
    await pump(tester, (c) => ForgotPasswordScreen(controller: c));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Đặt mật khẩu mới'), findsOneWidget);
    expect(find.textContaining('48 giờ'), findsNothing);
  });

  testWidgets('quên mật khẩu mà hủy Windows Hello / vân tay: hiện hộp nhận cả mã khôi phục, không đi tiếp', (tester) async {
    final c = await pump(tester, (c) => ForgotPasswordScreen(controller: c));
    final auth = _CancelledAuth();
    c.debugLocalAuth = auth;
    c.debugExpireVerification();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Đặt mật khẩu mới'));
    await tester.pumpAndSettle();
    expect(auth.calls, 1);
    expect(find.text('Xác thực để tiếp tục'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Mật khẩu kho hoặc mã khôi phục'), findsOneWidget);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.byType(NewPasswordPage), findsNothing);
  });

  testWidgets('khôi phục tài khoản: chỉ tiếp tục được khi có tên đăng nhập và mã', (tester) async {
    await pump(tester, (c) => RecoverAccountScreen(controller: c, url: 'https://vankey.example.com'));
    bool enabled() => tester.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;
    expect(enabled(), isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Tên đăng nhập'), 'nguoi.dung');
    await tester.pump();
    expect(enabled(), isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Mã khôi phục'), 'ABCD');
    await tester.pump();
    expect(enabled(), isTrue);
    expect(find.textContaining('https://vankey.example.com'), findsOneWidget);
  });
}

/// Máy có Windows Hello / vân tay nhưng người dùng bấm hủy.
class _CancelledAuth implements LocalAuthentication {
  int calls = 0;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> get canCheckBiometrics async => true;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => [BiometricType.fingerprint];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #authenticate) {
      calls++;
      return Future<bool>.value(false);
    }
    return super.noSuchMethod(invocation);
  }
}
