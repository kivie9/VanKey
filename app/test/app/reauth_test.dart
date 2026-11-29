// Xác thực lại trước khi xem, chép, sửa, xóa bí mật; mã 2FA và thông tin thường vẫn dùng ngay.
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/constants.dart';
import 'package:vankey/app/screens/item_detail_screen.dart';
import 'package:vankey/app/screens/item_editor_screen.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/clipboard.dart';

const _pass = 'mat-khau-xac-thuc-lai-123';
const _dialog = 'Xác thực để tiếp tục';

void main() {
  group('giao diện', () {
    late VaultController c;
    late Item item;
    final copied = <String>[];

    setUp(() {
      copied.clear();
      c = VaultController()..debugUnlock();
      c.debugLocalAuth = _FakeAuth(available: false, result: false); // mặc định: máy chưa thiết lập
      item = Item.create(type: ItemType.login, title: 'GitHub', clock: c.clock, values: {'username': 'van.le', 'password': 'Sup3r-Secret!'});
      c.upsert(item);
    });

    Future<void> open(WidgetTester t) async {
      await t.binding.setSurfaceSize(const Size(420, 1200));
      addTearDown(() => t.binding.setSurfaceSize(null));
      mockClipboard(t, copied.add);
      await t.pumpWidget(MaterialApp(home: ItemDetailScreen(controller: c, itemId: item.id)));
      await t.pump();
    }

    Future<void> expectBlocked(WidgetTester t, Finder button) async {
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text(_dialog), findsOneWidget);
      await t.tap(find.text('Hủy'));
      await t.pumpAndSettle();
      expect(find.text(_dialog), findsNothing);
    }

    testWidgets('máy đã có Windows Hello / vân tay: dùng luôn, chưa cần bật mở khóa sinh trắc', (t) async {
      final auth = _FakeAuth(result: true);
      c.debugLocalAuth = auth;
      await open(t);
      c.debugExpireVerification();
      expect(c.biometricEnabled, isFalse);
      await t.tap(find.byTooltip('Hiện').first);
      await t.pumpAndSettle();
      expect(auth.calls, 1);
      expect(find.text(_dialog), findsNothing);
      expect(find.text('Sup3r-Secret!'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
    });

    testWidgets('hủy Windows Hello / vân tay: còn đường nhập mật khẩu, bí mật vẫn ẩn', (t) async {
      c.debugLocalAuth = _FakeAuth(result: false);
      await open(t);
      c.debugExpireVerification();
      await expectBlocked(t, find.byTooltip('Hiện').first);
      expect(find.text('Sup3r-Secret!'), findsNothing);
    });

    testWidgets('vừa xác thực: hiện mật khẩu ngay, không hỏi', (t) async {
      await open(t);
      await t.tap(find.byTooltip('Hiện').first);
      await t.pump();
      expect(find.text(_dialog), findsNothing);
      expect(find.text('Sup3r-Secret!'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
    });

    testWidgets('hết hạn: hiện, chép, sửa đều bị hỏi; hủy thì không có gì xảy ra', (t) async {
      await open(t);
      c.debugExpireVerification();
      await expectBlocked(t, find.byTooltip('Hiện').first);
      expect(find.text('Sup3r-Secret!'), findsNothing);
      await expectBlocked(t, find.byTooltip('Chép').last);
      expect(copied, isEmpty);
      await expectBlocked(t, find.byTooltip('Sửa'));
      expect(find.byType(ItemEditorScreen), findsNothing);
    });

    testWidgets('hết hạn: xóa phải qua cả hộp thoại xác nhận lẫn xác thực', (t) async {
      await open(t);
      c.debugExpireVerification();
      await t.tap(find.byTooltip('Xóa vào thùng rác'));
      await t.pumpAndSettle();
      await expectBlocked(t, find.text('Chuyển vào thùng rác'));
      expect(c.data.byId(item.id)!.inTrash, isFalse);
    });

    testWidgets('hết hạn: tên đăng nhập (không bí mật) vẫn chép ngay', (t) async {
      await open(t);
      c.debugExpireVerification();
      await t.tap(find.byTooltip('Chép').first);
      await t.pump();
      expect(find.text(_dialog), findsNothing);
      expect(copied, contains('van.le'));
      await t.pump(const Duration(seconds: 31));
    });
  });

  group('kho thật', () {
    late Directory dir;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('vk_reauth_');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('đúng mật khẩu hoặc mã khôi phục thì qua; sai thì bị chặn và bị bắt chờ', () async {
      final c = VaultController();
      addTearDown(c.dispose);
      await c.init(dir: dir);
      await c.createVault(_pass);
      final recovery = c.pendingRecovery!;
      c.confirmRecoverySaved();
      expect(c.recentlyVerified, isTrue);

      c.debugExpireVerification();
      expect(await c.reauthWithSecret(_pass), isNull);
      expect(c.recentlyVerified, isTrue);

      c.debugExpireVerification();
      expect(await c.reauthWithSecret(recovery), isNull);

      c.debugExpireVerification();
      for (var i = 0; i < LockPolicy.freeAttempts; i++) {
        expect(await c.reauthWithSecret('sai-$i'), isNotNull);
      }
      expect(await c.reauthWithSecret(_pass), isNotNull, reason: 'đang trong thời gian chờ');
      expect(c.recentlyVerified, isFalse);
    });

    test('khóa kho thì hết hiệu lực; mở bằng khóa đã ghi nhớ không tính là đã xác thực', () async {
      final a = VaultController();
      addTearDown(a.dispose);
      await a.init(dir: dir);
      await a.createVault(_pass);
      a.confirmRecoverySaved();
      await a.setLockAfter(0);
      await a.lock();
      expect(a.recentlyVerified, isFalse);
      expect(await a.unlockWithPassphrase(_pass), isTrue);
      expect(a.recentlyVerified, isTrue);

      await a.setLockAfter(LockPolicy.never);
      await a.lock();
      await a.setLockAfter(LockPolicy.never);
      expect(await a.unlockWithPassphrase(_pass), isTrue);
      final b = VaultController();
      addTearDown(b.dispose);
      await b.init(dir: dir);
      expect(b.phase, Phase.unlocked);
      expect(b.recentlyVerified, isFalse);
    });
  });
}

/// Giả Windows Hello / vân tay đã thiết lập trên máy.
class _FakeAuth implements LocalAuthentication {
  _FakeAuth({required this.result, this.available = true});
  final bool result;
  final bool available;
  int calls = 0;

  @override
  Future<bool> isDeviceSupported() async => available;

  @override
  Future<bool> get canCheckBiometrics async => available;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => [if (available) BiometricType.strong];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #authenticate) {
      calls++;
      return Future<bool>.value(result);
    }
    return super.noSuchMethod(invocation);
  }
}
