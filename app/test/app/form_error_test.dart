// Lỗi của form phải nhìn thấy được: lỗi khi lưu mục không nằm khuất cuối form, tên đăng nhập sai quy tắc có lời báo.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/cloudflare_screens.dart';
import 'package:vankey/app/screens/item_editor_screen.dart';
import 'package:vankey/app/screens/onboarding_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/models.dart';

const _badKey = 'Khóa 2FA không hợp lệ (chỉ gồm chữ A–Z và số 2–7)';
String _badName(int min) => 'Tên đăng nhập gồm $min đến 32 ký tự: chữ thường, số, dấu chấm, gạch dưới hoặc gạch ngang, bắt đầu bằng chữ hoặc số.';

Future<void> _open(WidgetTester t, Widget page, Size size) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(home: page));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('khóa 2FA sai: bấm Lưu khi form đang ở đầu trang thì thấy ngay lời báo, sửa khóa thì lời báo mất', (t) async {
    final c = VaultController()..debugUnlock();
    // Cửa sổ thấp: phần cuối form nằm ngoài vùng nhìn.
    await _open(t, ItemEditorScreen(controller: c, startType: ItemType.login), const Size(900, 600));
    await t.enterText(find.widgetWithText(TextField, 'Tên'), 'Trang A');
    final key = find.widgetWithText(TextField, 'Khóa 2FA (không bắt buộc)');
    await t.scrollUntilVisible(key, 200, scrollable: find.byType(Scrollable).first);
    await t.enterText(key, 'ABC018!!');
    await t.drag(find.byType(ListView), const Offset(0, 2000));
    await t.pumpAndSettle();

    await t.tap(find.widgetWithText(FilledButton, 'Lưu'));
    await t.pumpAndSettle();

    expect(find.text(_badKey).hitTestable(), findsOneWidget);
    expect(c.data.items, isEmpty);

    await t.scrollUntilVisible(key, 200, scrollable: find.byType(Scrollable).first);
    await t.enterText(key, 'JBSWY3DPEHPK3PXP');
    await t.pump();
    expect(find.text(_badKey), findsNothing);
  });

  testWidgets('thiếu tên: lời báo mất khi nhập tên', (t) async {
    final c = VaultController()..debugUnlock();
    await _open(t, ItemEditorScreen(controller: c, startType: ItemType.login), const Size(900, 600));
    await t.tap(find.widgetWithText(FilledButton, 'Lưu'));
    await t.pump();
    expect(find.text('Nhập tên cho mục').hitTestable(), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Tên'), 'A');
    await t.pump();
    expect(find.text('Nhập tên cho mục'), findsNothing);
  });

  testWidgets('màn đầu: tên đăng nhập sai quy tắc có lời báo; để trống hoặc hợp lệ thì không', (t) async {
    await _open(t, OnboardingScreen(controller: VaultController(), serverOnly: true), const Size(420, 1100));
    await t.tap(find.text('Tạo tài khoản').first);
    await t.pump();
    final user = find.widgetWithText(TextField, 'Tên đăng nhập');
    expect(find.text(_badName(6)), findsNothing);
    await t.enterText(user, 'ab');
    await t.pump();
    expect(find.text(_badName(6)), findsOneWidget);
    expect(t.widget<TextField>(user).decoration!.errorMaxLines, greaterThan(1));
    expect(t.widget<TextField>(user).decoration!.helperMaxLines, greaterThan(1));
    await t.enterText(user, 'abcde');
    await t.pump();
    expect(find.text(_badName(6)), findsOneWidget, reason: 'tạo mới cần ít nhất 6 ký tự');
    await t.enterText(user, ' Nguoi.Dung ');
    await t.pump();
    expect(find.text(_badName(6)), findsNothing, reason: 'khoảng trắng và chữ hoa được chuẩn hóa');
    await t.enterText(user, '');
    await t.pump();
    expect(find.text(_badName(6)), findsNothing);
  });

  testWidgets('màn kết nối máy chủ: tên đăng nhập sai quy tắc cũng có lời báo', (t) async {
    await _open(t, CloudflareLoginScreen(controller: VaultController()), const Size(420, 1100));
    await t.enterText(find.widgetWithText(TextField, 'Tên đăng nhập'), 'a b');
    await t.pump();
    expect(find.text(_badName(3)), findsOneWidget);
  });
}
