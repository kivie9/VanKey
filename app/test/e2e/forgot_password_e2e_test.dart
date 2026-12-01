// Quên mật khẩu, chạy với máy chủ thật: khôi phục bằng recovery key và đặt lại từ thiết bị còn mở được kho.
// Mã trong tên test là mã tình huống của tài liệu thiết kế (A1, A2...).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/models.dart';

import '../helpers/node_server.dart';

const _user = 'quen.mat.khau';
const _old = 'mat-khau-cu-da-quen-123';
const _new = 'mat-khau-moi-dat-lai-456';

Future<void> _until(bool Function() cond, String what) async {
  final end = DateTime.now().add(const Duration(seconds: 40));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('quá thời gian chờ: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Mở khóa xong còn một lần đồng bộ chạy nền: chờ nó rồi mới hủy.
Future<void> _release(VaultController c) async {
  await c.debugResetRegistration;
  await Future<void>.delayed(const Duration(milliseconds: 100));
  await _until(() => c.syncStatus != SyncStatus.syncing, 'đồng bộ trước khi hủy');
  c.dispose();
}

class _World {
  _World(this.server, this.dir);
  final NodeServer server;
  final Directory dir;
  int _devices = 0;

  Future<VaultController> device() async {
    final d = Directory('${dir.path}${Platform.pathSeparator}d${_devices++}')..createSync(recursive: true);
    final c = VaultController();
    await c.init(dir: d);
    addTearDown(() => _release(c));
    return c;
  }

  Future<void> settle(VaultController c) async {
    await c.debugResetRegistration;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await _until(() => c.syncStatus != SyncStatus.syncing, 'đồng bộ');
    await c.syncNow();
    await _until(() => c.syncStatus != SyncStatus.syncing, 'đồng bộ');
  }

  /// Máy đầu tiên với một mục đã lên máy chủ. Trả về cả recovery key.
  Future<(VaultController, String)> account({bool recovery = false}) async {
    final a = await device();
    expect(await a.signUpWithServer(url: server.url, username: _user, password: _old, enableRecovery: recovery), isNull);
    expect(a.recoverySetupFailed, isFalse);
    final key = a.pendingRecovery!;
    a.confirmRecoverySaved();
    _note(a, 'đã đồng bộ');
    await settle(a);
    return (a, key);
  }

  /// Máy mới đăng nhập bằng [password]; `null` nếu bị từ chối.
  Future<VaultController?> signIn(String password) async {
    final c = await device();
    final r = await c.signInWithServer(url: server.url, username: _user, password: password);
    if (r.error != null) return null;
    await settle(c);
    return c;
  }

  Future<({RecoveryAttempt? attempt, String? error})> begin(VaultController c, String key) =>
      c.beginAccountRecovery(url: server.url, username: _user, recoveryText: key);

  /// Chạy trọn việc đặt mật khẩu mới bằng recovery key. Trả về recovery key mới.
  Future<String> recover(VaultController c, String key) async {
    final b = await begin(c, key);
    expect(b.error, isNull);
    final p = await c.prepareAccountRecovery(b.attempt!, _new);
    expect(p.error, isNull);
    expect(await c.completeAccountRecovery(p.plan!), isNull);
    await settle(c);
    return p.plan!.recoveryKey;
  }
}

void _note(VaultController c, String title) => c.upsert(Item.create(type: ItemType.note, title: title, clock: c.clock, values: {'content': title}));

Set<String> _titles(VaultController c) => {for (final i in c.data.items) i.title};

Future<void> main() async {
  final skip = await NodeServer.available() ? null : 'Không có Node trên máy này';

  void scenario(String name, Future<void> Function(_World w) body, {int? resetDelay}) {
    test(name, skip: skip, timeout: const Timeout(Duration(minutes: 5)), () async {
      final server = await NodeServer.start(resetDelay: resetDelay);
      addTearDown(server.stop);
      final tmp = Directory.systemTemp.createTempSync('vk_forgot_');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } on Object {
          // Windows có thể còn giữ file một lúc.
        }
      });
      await body(_World(server, tmp));
    });
  }

  scenario('A1: máy mới đặt mật khẩu mới bằng tên đăng nhập và recovery key', (w) async {
    final (a, key) = await w.account(recovery: true);
    final b = await w.device();
    final next = await w.recover(b, key);

    expect(b.phase, Phase.unlocked);
    expect(_titles(b), {'đã đồng bộ'});
    expect(next, isNot(key));
    expect(await w.signIn(_old), isNull, reason: 'mật khẩu cũ hết hiệu lực');
    expect(await w.signIn(_new), isNotNull);
    expect((await w.begin(await w.device(), key)).attempt, isNull, reason: 'mã cũ hết hiệu lực');
    expect((await w.begin(await w.device(), next)).error, isNull);
    await b.lock();
    expect(await b.unlockWithPassphrase(_new), isTrue);

    // Máy cũ bị gỡ phiên, kho trên máy còn nguyên (D12).
    await w.settle(a);
    expect(a.sessionRejected, isTrue);
    expect(_titles(a), {'đã đồng bộ'});
  });

  scenario('A2: máy còn kho, phiên bị từ chối và có thay đổi chưa gửi: đặt lại không mất gì', (w) async {
    final (a, key) = await w.account(recovery: true);
    final other = (await w.signIn(_old))!;
    final aDevice = (await other.cloudflareDevices()).singleWhere((d) => !d.current);
    await other.revokeCloudflareDevice(aDevice.id);
    _note(a, 'chưa gửi');
    await w.settle(a);
    expect(a.sessionRejected, isTrue);

    await a.lock();
    expect(await a.unlockWithRecovery(key), isTrue);
    await w.recover(a, key);

    expect(a.sessionRejected, isFalse);
    expect(_titles(a), {'đã đồng bộ', 'chưa gửi'});
    expect(_titles((await w.signIn(_new))!), {'đã đồng bộ', 'chưa gửi'});
    await a.lock();
    expect(await a.unlockWithPassphrase(_new), isTrue);
    expect(a.unlockEvents.map((e) => e.method), contains('recoveryReset'));
  });

  scenario('A3/A5: chưa bật thì không khôi phục được; bật bằng mã đang dùng rồi mới được', (w) async {
    final (a, key) = await w.account();
    expect((await w.begin(await w.device(), key)).attempt, isNull);
    expect((await a.accountRecoveryStatus()).enabled, isFalse);

    expect(await a.enableAccountRecoveryWithKey('sai-mat-khau-hoan-toan', key), isNotNull);
    expect((await a.accountRecoveryStatus()).enabled, isFalse);
    expect(await a.enableAccountRecoveryWithKey(_old, key), isNull);
    expect((await a.accountRecoveryStatus()).enabled, isTrue);
    expect((await w.begin(await w.device(), key)).error, isNull);

    expect(await a.disableAccountRecovery(_old), isNull);
    expect((await w.begin(await w.device(), key)).attempt, isNull);
  });

  scenario('B3: tạo mã mới không cần mật khẩu thì máy chủ tắt khôi phục; D3: mã cũ bị từ chối', (w) async {
    final (a, key) = await w.account(recovery: true);
    final fresh = await a.newRecoveryKey();
    await w.settle(a);
    expect((await a.accountRecoveryStatus()).enabled, isFalse);
    expect((await w.begin(await w.device(), key)).attempt, isNull);
    expect((await w.begin(await w.device(), fresh)).attempt, isNull);
  });

  scenario('tạo mã mới mà giữ khôi phục: chưa gửi gì trước khi lưu mã, gửi xong thì chỉ mã mới dùng được', (w) async {
    final (a, key) = await w.account(recovery: true);
    expect((await a.prepareRecoveryRotation('sai-mat-khau-hoan-toan')).rotation, isNull);
    final r = (await a.prepareRecoveryRotation(_old)).rotation!;
    expect((await w.begin(await w.device(), key)).error, isNull, reason: 'chưa commit thì mã cũ vẫn dùng được');

    expect(await a.commitRecoveryRotation(r), isNull);
    await w.settle(a);
    expect((await a.accountRecoveryStatus()).enabled, isTrue);
    expect(a.serverKeysUntrusted, isFalse);
    expect((await w.begin(await w.device(), key)).attempt, isNull);
    expect((await w.begin(await w.device(), r.recoveryKey)).error, isNull);
    await a.lock();
    expect(await a.unlockWithRecovery(r.recoveryKey), isTrue);
  });

  scenario('G2/B1: quên cả mật khẩu, đặt lại từ máy còn kho sau thời gian chờ, giữ tài khoản và dữ liệu', resetDelay: 0, (w) async {
    final (a, key) = await w.account();
    expect(await a.resetOption(), isA<ResetAfterWait>());
    await a.lock();
    expect(await a.unlockWithRecovery(key), isTrue);

    expect(await a.requestPasswordReset(), isNull);
    expect(a.resetPending!.own, isTrue);
    _note(a, 'chưa gửi');
    expect(await a.completePasswordReset(_new), isNull);
    await w.settle(a);

    expect(a.resetPending, isNull);
    expect(a.sessionRejected, isFalse);
    expect(a.serverKeysUntrusted, isFalse);
    expect(await w.signIn(_old), isNull);
    expect(_titles((await w.signIn(_new))!), {'đã đồng bộ', 'chưa gửi'});
    await a.lock();
    expect(await a.unlockWithPassphrase(_new), isTrue);
    await a.lock();
    expect(await a.unlockWithRecovery(key), isTrue, reason: 'recovery key không đổi');
  });

  scenario('G2/D13/D14: máy khác thấy yêu cầu và hủy bằng mật khẩu; chưa hết giờ thì không hoàn tất được', (w) async {
    final (a, _) = await w.account();
    final b = (await w.signIn(_old))!;
    expect(await a.requestPasswordReset(), isNull);
    expect(await a.completePasswordReset(_new), isNotNull);
    expect(await a.unlockWithPassphrase(_old), isTrue, reason: 'chưa đổi gì trên máy');

    await w.settle(b);
    expect(b.resetPending!.own, isFalse);
    expect(await b.cancelPasswordReset(), isNotNull, reason: 'không có mật khẩu thì không hủy được yêu cầu của máy khác');
    expect(await b.cancelPasswordReset(password: _old), isNull);
    await w.settle(a);
    expect(a.resetPending, isNull);

    // Đăng nhập đúng mật khẩu ở nơi khác cũng hủy yêu cầu.
    expect(await a.requestPasswordReset(), isNull);
    expect(await w.signIn(_old), isNotNull);
    await w.settle(a);
    expect(a.resetPending, isNull);

    // Máy gửi tự hủy không cần mật khẩu.
    expect(await a.requestPasswordReset(), isNull);
    expect(await a.cancelPasswordReset(), isNull);
  });

  scenario('G2: người dùng tắt thì mở khóa bằng mật khẩu không tự bật lại', (w) async {
    final (a, _) = await w.account();
    expect(await a.setVaultResetEnabled(false, _old), isNull);
    await a.lock();
    expect(await a.unlockWithPassphrase(_old), isTrue);
    await w.settle(a);
    final option = await a.resetOption();
    expect(option, isA<ResetBlocked>().having((o) => o.reason, 'reason', ResetBlock.turnedOff));
    expect(await a.requestPasswordReset(), isNotNull);

    expect(await a.setVaultResetEnabled(true, _old), isNull);
    expect(await a.resetOption(), isA<ResetAfterWait>());
  });

  scenario('G2: thiết bị đăng nhập sau cũng tự đăng ký và đặt lại được; máy mất phiên thì không', resetDelay: 0, (w) async {
    final (a, _) = await w.account();
    final b = (await w.signIn(_old))!;
    expect(await b.requestPasswordReset(), isNull);
    expect(await b.completePasswordReset(_new), isNull);
    await w.settle(a);
    expect(a.sessionRejected, isTrue);
    expect(await a.resetOption(), isA<ResetBlocked>().having((o) => o.reason, 'reason', ResetBlock.sessionRejected));
    expect(await w.signIn(_new), isNotNull);
  });

  test('D9/A6: kho chỉ trên máy đặt lại được ngay', () async {
    final tmp = Directory.systemTemp.createTempSync('vk_local_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on Object {
        // Windows có thể còn giữ file một lúc.
      }
    });
    final c = VaultController();
    await c.init(dir: tmp);
    addTearDown(() => _release(c));
    await c.createVault(_old);
    final key = c.pendingRecovery!;
    c.confirmRecoverySaved();
    _note(c, 'cục bộ');
    await c.lock();
    expect(await c.unlockWithRecovery(key), isTrue);
    expect(await c.resetOption(), isA<ResetNow>());
    expect(await c.setPassword(_new), isNull);
    await c.lock();
    expect(await c.unlockWithPassphrase(_new), isTrue);
    expect(_titles(c), {'cục bộ'});
  });
}
