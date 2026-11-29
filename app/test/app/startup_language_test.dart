// Ngôn ngữ đã lưu khác ngôn ngữ hệ thống: app phải qua được vòng quay khởi động, không kẹt ở màn cũ.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/onboarding_screen.dart';
import 'package:vankey/main.dart';

void main() {
  testWidgets('hệ thống tiếng Anh, cài đặt tiếng Việt: khởi động xong vào được màn đầu', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('vk_lang_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}${Platform.pathSeparator}settings.json').writeAsStringSync(jsonEncode({'language': 'vi'}));
    tester.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null));

    await tester.pumpWidget(const VanKeyApp());
    // Đọc file cài đặt là I/O thật: phải cho chạy ngoài đồng hồ giả của test.
    for (var i = 0; i < 40 && find.byType(OnboardingScreen).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
