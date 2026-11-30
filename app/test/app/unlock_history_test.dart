// Lịch sử mở khóa trong app: ghi cách mở và các lần nhập sai (kể cả khi app bị tắt giữa chừng), báo sau khi mở.
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/home_screen.dart';
import 'package:vankey/app/screens/unlock_history_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/unlock_log.dart';

const _pass = 'mat-khau-dung-123';

Future<VaultController> _open(Directory dir) async {
  final c = VaultController();
  await c.init(dir: dir);
  addTearDown(c.dispose);
  return c;
}

List<String> _log(VaultController c) => [for (final e in c.unlockEvents) '${e.method}:${e.ok}'];

void main() {
  late Directory dir;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('vk_log_');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('ghi lần mở và lần nhập sai trước đó; lần sai còn giữ sau khi tắt app; lịch sử nằm ở file riêng', () async {
    final a = await _open(dir);
    await a.createVault(_pass);
    final recovery = a.pendingRecovery!;
    a.confirmRecoverySaved();
    await a.setLockAfter(0);
    expect(_log(a), isEmpty, reason: 'tạo kho không phải mở khóa');
    await a.lock();

    expect(await a.unlockWithPassphrase('sai-1'), isFalse);
    expect(await a.unlockWithPassphrase('sai-2'), isFalse);

    final b = await _open(dir); // tắt app khi vẫn đang khóa
    expect(await b.unlockWithPassphrase(_pass), isTrue);
    expect(_log(b), ['password:true', 'password:false', 'password:false']);
    expect(b.unlockEvents.every((e) => e.deviceId == b.deviceId), isTrue);
    expect(b.data.extra, isEmpty, reason: 'lịch sử không nằm trong dữ liệu kho');
    expect(File('${dir.path}${Platform.pathSeparator}unlock_history.bin').existsSync(), isTrue);
    expect(b.takeFailedBeforeUnlock(), 2);
    expect(b.takeFailedBeforeUnlock(), 0, reason: 'chỉ báo một lần');
    await b.lock();

    final c = await _open(dir);
    expect(await c.unlockWithRecovery(recovery), isTrue);
    expect(_log(c).first, 'recovery:true');
    expect(_log(c), hasLength(4), reason: 'lịch sử cũ đọc lại từ file, lần sai không bị ghi hai lần');
    expect(c.takeFailedBeforeUnlock(), 0);
    expect(await const FlutterSecureStorage().read(key: 'vault.unlock.pending'), isNull);
  });

  test('nhập sai khi xác thực lại được ghi ngay; xóa kho thì xóa luôn lần sai đang giữ', () async {
    final a = await _open(dir);
    await a.createVault(_pass);
    a.confirmRecoverySaved();
    expect(await a.reauthWithSecret('sai'), isNotNull);
    expect(_log(a), ['reauth:false']);

    await a.setLockAfter(0);
    await a.lock();
    await a.unlockWithPassphrase('sai');
    expect(await const FlutterSecureStorage().read(key: 'vault.unlock.pending'), isNotNull);
    await a.resetVault();
    expect(await const FlutterSecureStorage().read(key: 'vault.unlock.pending'), isNull);
  });

  testWidgets('màn lịch sử hiện cách mở, lần sai và đánh dấu máy này', (t) async {
    final c = VaultController()..debugUnlock();
    c.debugUnlockEvents = [
      UnlockEvent(id: '2', at: DateTime.utc(2026, 1, 2), deviceId: 'khac', deviceName: 'Android', method: UnlockMethod.biometric, ok: false),
      UnlockEvent(id: '1', at: DateTime.utc(2026, 1, 1), deviceId: c.deviceId, deviceName: 'Windows', method: UnlockMethod.password),
    ];
    await t.pumpWidget(MaterialApp(home: UnlockHistoryScreen(controller: c)));
    await t.pumpAndSettle();
    expect(find.text('Mật khẩu'), findsOneWidget);
    expect(find.text('Nhập sai: Sinh trắc học'), findsOneWidget);
    expect(find.textContaining('Windows (máy này)'), findsOneWidget);
    expect(find.textContaining('Android'), findsOneWidget);
  });

  testWidgets('màn chính không báo gì khi không có lần nhập sai', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = VaultController()..debugUnlock();
    await t.pumpWidget(MaterialApp(home: HomeScreen(controller: c)));
    await t.pump();
    expect(find.byType(SnackBar), findsNothing);
  });
}
