// Ô nhập bí mật nào cũng có nút mắt để người dùng kiểm tra mình đã nhập gì.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/cloudflare_screens.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/app/widgets/secret_field.dart';

bool _hidden(WidgetTester t, Finder field) => t.widget<TextField>(find.descendant(of: field, matching: find.byType(TextField))).obscureText;

void main() {
  testWidgets('che sẵn; bấm mắt thì hiện, bấm lại thì che; mỗi ô một nút riêng', (t) async {
    final a = TextEditingController(), b = TextEditingController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          SecretField(controller: a, decoration: const InputDecoration(labelText: 'A')),
          SecretField(controller: b, decoration: const InputDecoration(labelText: 'B')),
        ]),
      ),
    ));
    final first = find.byType(SecretField).first, second = find.byType(SecretField).last;
    expect(_hidden(t, first), isTrue);

    await t.tap(find.byTooltip('Hiện').first);
    await t.pump();
    expect(_hidden(t, first), isFalse);
    expect(_hidden(t, second), isTrue);

    await t.tap(find.byTooltip('Ẩn'));
    await t.pump();
    expect(_hidden(t, first), isTrue);
  });

  testWidgets('đăng nhập máy chủ: ô mật khẩu có nút mắt', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = VaultController()..debugUnlock();
    addTearDown(c.dispose);
    await t.pumpWidget(MaterialApp(home: CloudflareLoginScreen(controller: c)));
    final field = find.widgetWithText(SecretField, 'Mật khẩu tài khoản');
    expect(field, findsOneWidget);
    await t.tap(find.descendant(of: field, matching: find.byTooltip('Hiện')));
    await t.pump();
    expect(_hidden(t, field), isFalse);
  });

  test('không màn nào tự dựng ô che chữ mà thiếu nút mắt', () {
    final offenders = [
      for (final f in Directory('lib/app').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && RegExp(r'obscureText:\s*true\b').hasMatch(f.readAsStringSync())) f.path,
    ];
    expect(offenders, isEmpty, reason: 'dùng SecretField (lib/app/widgets/secret_field.dart)');
  });
}
