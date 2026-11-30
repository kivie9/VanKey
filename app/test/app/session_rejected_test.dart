import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/home_screen.dart';
import 'package:vankey/app/theme.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/app/widgets/session_rejected.dart';

const _title = 'Máy chủ không còn chấp nhận phiên đăng nhập này';
const _banner = 'Máy chủ từ chối phiên đăng nhập, kho đang không đồng bộ. Bấm để xem lựa chọn.';

void main() {
  for (final (name, size) in [('điện thoại', const Size(390, 800)), ('máy tính', const Size(1100, 800))]) {
    testWidgets('$name: hộp thoại tự mở một lần, "Để sau" còn dải nhắc để mở lại, không có lựa chọn xóa', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = VaultController()..debugUnlock();
      await tester.pumpWidget(MaterialApp(theme: AppTheme.build(Brightness.light, 1), home: HomeScreen(controller: c)));
      await tester.pump();
      expect(find.text(_banner), findsNothing);

      c.debugRejectSession('a.b');
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      for (final label in ['Đăng nhập lại', 'Tạo lại tài khoản', 'Xuất bản sao lưu', 'Chỉ dùng trên máy này', 'Để sau']) {
        expect(find.descendant(of: dialog, matching: find.text(label)), findsOneWidget);
      }
      expect(find.descendant(of: dialog, matching: find.textContaining('Xóa')), findsNothing);
      expect(find.descendant(of: dialog, matching: find.textContaining('Đăng xuất')), findsNothing);

      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);

      // Một lần đồng bộ lỗi nữa không mở lại hộp thoại.
      c.debugRejectSession('a.b');
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);

      await tester.tap(find.text(_banner));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);

      // Phải xác nhận mới tắt đồng bộ; hủy thì giữ nguyên.
      await tester.tap(find.text('Chỉ dùng trên máy này'));
      await tester.pumpAndSettle();
      expect(find.text('Chỉ dùng trên máy này?'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(c.sessionRejected, isTrue);
    });
  }

  for (final (label, heading) in [('Đăng nhập lại', 'Đăng nhập máy chủ'), ('Tạo lại tài khoản', 'Tạo tài khoản máy chủ')]) {
    testWidgets('"$label" mở màn kết nối đúng chế độ, điền sẵn tên đăng nhập', (tester) async {
      tester.view
        ..physicalSize = const Size(420, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = VaultController()..debugUnlock();
      await tester.pumpWidget(MaterialApp(theme: AppTheme.build(Brightness.light, 1), home: HomeScreen(controller: c)));
      c.debugRejectSession('a.b');
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
      expect(find.widgetWithText(TextField, 'a.b'), findsOneWidget);
    });
  }

  testWidgets('đăng xuất khi bị từ chối: cảnh báo mất cả kho, có nút xuất sao lưu, hủy thì giữ nguyên', (tester) async {
    final c = VaultController()
      ..debugUnlock()
      ..debugRejectSession('a.b');
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(Brightness.light, 1),
      home: Builder(builder: (context) => TextButton(onPressed: () => confirmRejectedSignOut(context, c), child: const Text('mở'))),
    ));
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    expect(find.text('Xóa kho trên máy này?'), findsOneWidget);
    expect(find.textContaining('xóa toàn bộ kho trên máy này'), findsOneWidget);
    expect(find.text('Xuất bản sao lưu'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(c.phase, Phase.unlocked);
    expect(c.sessionRejected, isTrue);
  });
}
