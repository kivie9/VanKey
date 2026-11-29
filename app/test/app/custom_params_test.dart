// Tham số tùy chỉnh của máy chủ tự dựng, và dòng tài khoản / menu khi mất phiên đăng nhập.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/server_screen.dart';
import 'package:vankey/app/screens/settings_tab.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/sync/cloudflare_sync.dart';

class _RealHttp extends HttpOverrides {}

void main() {
  late Directory dir;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vk_params_');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<VaultController> open() async {
    final c = VaultController();
    await c.init(dir: dir);
    addTearDown(c.dispose);
    return c;
  }

  test('header chỉ gửi tới đúng máy chủ tự dựng, còn sau khi mở lại, bỏ khi về máy chủ VanKey', () async {
    final a = await open();
    await a.setServer(selfHostUrl: 'https://kho.example.com', headers: {'X-Token': 'abc', 'Authorization': 'x', 'X-Bad': 'a\r\nb'});
    expect(a.serverHeaders, {'X-Token': 'abc'});
    expect(a.headersFor('https://kho.example.com/'), {'X-Token': 'abc'});
    expect(a.headersFor('https://khac.example.com'), isEmpty);

    final b = await open();
    expect(b.serverHeaders, {'X-Token': 'abc'});
    await b.setServer();
    expect(b.serverHeaders, isEmpty);
    expect((await open()).serverHeaders, isEmpty);
  });

  test('API gửi header thêm và không đi theo chuyển hướng', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <String>[];
    server.listen((r) async {
      seen.add('${r.uri.path} ${r.headers.value('x-token')} ${r.headers.value('authorization')}');
      if (r.uri.path == '/move') {
        r.response.statusCode = 302;
        r.response.headers.set('location', '/elsewhere');
      }
      await r.response.close();
    });
    // Test widget trong cùng file thay HttpClient bằng bản giả: ở đây cần bản thật.
    final api = HttpOverrides.runWithHttpOverrides(() => CloudflareApi(extraHeaders: (_) => {'X-Token': 'abc'}), _RealHttp());
    addTearDown(api.close);
    final base = 'http://127.0.0.1:${server.port}';
    await api.send('GET', base, '/a', token: 't');
    final (status, _, _) = await api.send('GET', base, '/move');
    expect(status, 302);
    expect(seen, ['/a abc Bearer t', '/move abc null']);
  });

  testWidgets('màn Máy chủ: thêm tham số, chặn tên do app tự đặt', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final c = VaultController();
    await tester.pumpWidget(MaterialApp(home: ServerScreen(controller: c)));
    await tester.tap(find.text('Tự dựng máy chủ (self-host)'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'Địa chỉ máy chủ'), 'https://kho.example.com');
    await tester.tap(find.text('Thêm tham số'));
    await tester.pump();
    bool canSave() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Lưu')).onPressed != null;
    expect(canSave(), isTrue); // dòng trống được bỏ qua
    await tester.enterText(find.widgetWithText(TextField, 'Tên'), 'Authorization');
    await tester.pump();
    expect(canSave(), isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Tên'), 'CF-Access-Client-Id');
    await tester.pump();
    expect(canSave(), isTrue);
    await tester.tap(find.byTooltip('Xóa'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Tên'), findsNothing);
  });

  testWidgets('mất phiên đăng nhập: vẫn hiện tên tài khoản, Đăng xuất và link ở cuối menu', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    File('${dir.path}${Platform.pathSeparator}settings.json').writeAsStringSync(jsonEncode({
      'sync': {'type': 'cloudflare', 'url': 'https://kho.example.com', 'username': 'long.van'},
    }));
    final c = VaultController();
    await tester.runAsync(() => c.init(dir: dir));
    addTearDown(c.dispose);
    expect(c.cfSession, isNull);
    expect(c.accountName, 'long.van');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SettingsTab(controller: c))));
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('Đăng xuất'), greaterThan(y('Giới thiệu')));
    // Hai link là nút tròn nằm ngang hàng, dưới Đăng xuất.
    final github = tester.getCenter(find.byTooltip('GitHub'));
    final site = tester.getCenter(find.byTooltip('Trang web'));
    expect(github.dy, greaterThan(y('Đăng xuất')));
    expect(site.dy, github.dy);
    expect(site.dx, greaterThan(github.dx));

    await tester.tap(find.text('Tài khoản'));
    await tester.pumpAndSettle();
    expect(find.text('long.van'), findsOneWidget);
    expect(find.text('Cần đăng nhập lại vào máy chủ.'), findsOneWidget);
    expect(find.text('Chỉ lưu trên máy này'), findsNothing);
  });
}
