// "Ghi chú bảo mật": ghi chú mặc định là ghi chú thường; chỉ khi bật mới bị che và loại khỏi tìm kiếm.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/item_detail_screen.dart';
import 'package:vankey/app/screens/item_editor_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/import_export/imported_item.dart';
import 'package:vankey/core/vault/models.dart';
import 'package:vankey/core/vault/search.dart';

VaultController _ctrl() => VaultController()..debugUnlock();

Future<void> _tall(WidgetTester t) async {
  await t.binding.setSurfaceSize(const Size(420, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
}

Field _field(Item i, String key) => i.fields.singleWhere((f) => f.key == key);

Future<void> _save(WidgetTester t) async {
  await t.tap(find.text('Lưu').first);
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t, Widget page) async {
  await t.pumpWidget(MaterialApp(key: UniqueKey(), home: page));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('ghi chú mới: công tắc tắt, hiện thẳng ở chi tiết, sửa không bị che', (t) async {
    await _tall(t);
    final c = _ctrl();
    await _open(t, ItemEditorScreen(controller: c, startType: ItemType.note));
    expect(t.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Ghi chú bảo mật')).value, isFalse);
    await t.enterText(find.byType(TextField).first, 'Việc nhà');
    await t.enterText(find.widgetWithText(TextField, 'Nội dung'), 'mua sữa và bánh');
    await _save(t);
    final item = c.data.items.single;
    expect(_field(item, 'content').secret, isFalse);

    await _open(t, ItemDetailScreen(controller: c, itemId: item.id));
    expect(find.text('mua sữa và bánh'), findsOneWidget);

    await _open(t, ItemEditorScreen(controller: c, existing: item));
    expect(find.text('Hiện để sửa'), findsNothing);
  });

  testWidgets('bật ghi chú bảo mật: bị che ở chi tiết và khi sửa; tắt đi thì hiện lại', (t) async {
    await _tall(t);
    final c = _ctrl();
    await _open(t, ItemEditorScreen(controller: c, startType: ItemType.note));
    await t.enterText(find.byType(TextField).first, 'Tủ đồ');
    await t.enterText(find.widgetWithText(TextField, 'Nội dung'), 'mã tủ 4821');
    await t.tap(find.text('Ghi chú bảo mật'));
    await t.pump();
    await _save(t);
    var item = c.data.items.single;
    expect(_field(item, 'content').secret, isTrue);

    await _open(t, ItemDetailScreen(controller: c, itemId: item.id));
    expect(find.text('mã tủ 4821'), findsNothing);
    await t.tap(find.byTooltip('Hiện').first);
    await t.pump();
    expect(find.text('mã tủ 4821'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // hủy hẹn giờ tự che

    await _open(t, ItemEditorScreen(controller: c, existing: item));
    expect(find.text('Hiện để sửa'), findsOneWidget);
    await t.tap(find.text('Ghi chú bảo mật'));
    await t.pump();
    await _save(t);
    item = c.data.items.single;
    expect(_field(item, 'content').secret, isFalse);
    expect(_field(item, 'content').value, 'mã tủ 4821', reason: 'đổi chế độ không làm mất nội dung');
  });

  testWidgets('ô ghi chú của mục đăng nhập: có công tắc riêng và giữ lựa chọn khi sửa lại', (t) async {
    await _tall(t);
    final c = _ctrl();
    await _open(t, ItemEditorScreen(controller: c, startType: ItemType.login));
    await t.enterText(find.byType(TextField).first, 'GitHub');
    await t.enterText(find.widgetWithText(TextField, 'Ghi chú'), 'tài khoản công việc');
    await _save(t);
    expect(_field(c.data.items.single, 'notes').secret, isFalse);

    await _open(t, ItemEditorScreen(controller: c, existing: c.data.items.single));
    await t.tap(find.text('Ghi chú bảo mật'));
    await t.pump();
    await _save(t);
    expect(_field(c.data.items.single, 'notes').secret, isTrue);

    await _open(t, ItemEditorScreen(controller: c, existing: c.data.items.single));
    expect(t.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Ghi chú bảo mật')).value, isTrue);
    await _save(t);
    expect(_field(c.data.items.single, 'notes').secret, isTrue);
  });

  test('chỉ ghi chú thường mới được tìm theo nội dung và hiện làm dòng phụ', () {
    final c = _ctrl();
    Item note(String text, {required bool secret}) {
      final i = Item.create(type: ItemType.note, title: secret ? 'Kín' : 'Mở', clock: c.clock, values: {'content': text});
      return i.copyWith(fields: [for (final f in i.fields) f.copyWith(secret: secret)]);
    }

    final plain = note('con mèo vàng', secret: false);
    final hidden = note('con chó đen', secret: true);
    expect(plain.subtitle, 'con mèo vàng');
    expect(hidden.subtitle, isEmpty);
    expect(matchesQuery(plain, 'mèo'), isTrue);
    expect(matchesQuery(hidden, 'chó'), isFalse);
  });

  test('ghi chú nhập từ nơi khác vào ở chế độ bảo mật', () {
    final item = ImportedItem(title: 'x', type: ItemType.note, notes: 'bí mật').toItem(clock: _ctrl().clock);
    expect(_field(item, 'content').secret, isTrue);
  });
}
