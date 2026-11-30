// Màn khôi phục: nhập sai thì báo lỗi, đúng thì xem trước rồi mới thêm vào kho.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/restore_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/errors.dart';
import 'package:vankey/core/vault/models.dart';

void main() {
  testWidgets('sai mật khẩu báo lỗi; đúng thì xem trước, chỉ thêm sau khi bấm Khôi phục', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = VaultController()..debugUnlock();
    final item = Item.create(type: ItemType.login, title: 'GitHub', clock: c.clock, values: {'username': 'van'});
    final backup = const VaultData().upsert(item).toJson();

    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => RestoreScreen(
                controller: c,
                bytes: Uint8List(0),
                read: (_, secret) async => secret == 'dung' ? backup : throw const AuthenticationFailedException(),
              ),
            )),
            child: const Text('mo'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('mo'));
    await t.pumpAndSettle();

    await t.enterText(find.byType(TextField), 'sai');
    await t.pump();
    await t.tap(find.text('Mở file'));
    await t.pumpAndSettle();
    expect(find.text('Mật khẩu hoặc mã khôi phục không mở được file này.'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'dung');
    await t.pump();
    await t.tap(find.text('Mở file'));
    await t.pumpAndSettle();
    expect(find.text('Sẽ khôi phục 1 mục'), findsOneWidget);
    expect(c.data.items, isEmpty);

    await t.tap(find.text('Khôi phục'));
    await t.pumpAndSettle();
    expect(c.data.items.single.title, 'GitHub');
    expect(find.text('Đã khôi phục 1 mục'), findsOneWidget);
  });
}
