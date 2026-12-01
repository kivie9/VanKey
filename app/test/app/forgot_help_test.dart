// Liên kết hướng dẫn: đúng trang theo ngôn ngữ, khớp trang có trên web, và có ở những chỗ người dùng bị kẹt.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/constants.dart';
import 'package:vankey/app/i18n.dart';
import 'package:vankey/app/legal.dart';
import 'package:vankey/app/screens/forgot_password_screen.dart';
import 'package:vankey/app/screens/unlock_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/app/widgets/forgot_help_link.dart';

void main() {
  test('đường dẫn theo ngôn ngữ, và mỗi đường dẫn có trang trong site/', () {
    expect(Legal.uri(LegalPage.forgotPassword).toString(), '${Legal.siteUrl}/quen-mat-khau/');
    Lang.set(LangCode.en);
    addTearDown(() => Lang.set(LangCode.vi));
    expect(Legal.uri(LegalPage.forgotPassword).toString(), '${Legal.siteUrl}/en/forgot-password/');
    for (final path in [LegalPage.forgotPassword.viPath, LegalPage.forgotPassword.enPath]) {
      expect(File('../site/src/pages${path}index.astro').existsSync(), isTrue, reason: path);
    }
  }, skip: Directory('../site').existsSync() ? false : 'không có thư mục site');

  Future<VaultController> pump(WidgetTester t, Widget Function(VaultController) child) async {
    await t.binding.setSurfaceSize(const Size(420, 1300));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = VaultController()..debugUnlock();
    addTearDown(c.dispose);
    await t.pumpWidget(MaterialApp(home: child(c)));
    await t.pumpAndSettle();
    return c;
  }

  testWidgets('màn quên mật khẩu và màn khôi phục có liên kết', (t) async {
    await pump(t, (c) => ForgotPasswordScreen(controller: c));
    expect(find.byType(ForgotHelpLink), findsOneWidget);
    await pump(t, (c) => RecoverAccountScreen(controller: c, url: 'https://vankey.example.com'));
    expect(find.byType(ForgotHelpLink), findsOneWidget);
  });

  testWidgets('màn khóa: hiện khi chọn dùng recovery key hoặc khi phiên bị từ chối', (t) async {
    final c = await pump(t, (c) => UnlockScreen(controller: c));
    expect(find.byType(ForgotHelpLink), findsNothing);
    await t.tap(find.text('Quên mật khẩu? Dùng mã khôi phục'));
    await t.pump();
    expect(find.byType(ForgotHelpLink), findsOneWidget);
    await t.tap(find.text('Dùng mật khẩu'));
    await t.pump();
    c.debugRejectSession('nguoi.dung');
    await t.pump();
    expect(find.byType(ForgotHelpLink), findsOneWidget);
  });
}
