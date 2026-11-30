import 'dart:io';

import '../core/errors.dart';
import '../core/sync/unlock_remote.dart';
import '../core/vault/unlock_log.dart';
import '../core/vault/vault_session.dart';
import '../core/vault/vault_storage.dart';

/// Lịch sử mở khóa của máy này: giữ trong bộ nhớ khi kho đang mở, lưu vào file riêng đã mã hóa, gửi và nhận
/// với máy chủ. Mọi thao tác chạy lần lượt, nên không có hai lần ghi chen nhau.
final class UnlockHistoryStore {
  UnlockHistoryStore(this.file);

  final File file;
  UnlockHistory _history = const UnlockHistory();
  String? _loadedFor;
  Future<void> _queue = Future<void>.value();

  List<UnlockEvent> get events => _history.events;
  bool get hasUnsent => _history.unsent.isNotEmpty;

  Future<T> _locked<T>(Future<T> Function() op) {
    final result = _queue.then((_) => op());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _ensureLoaded(VaultSession session) async {
    if (_loadedFor == session.vaultId) return;
    _history = const UnlockHistory();
    try {
      if (await file.exists()) _history = UnlockHistory.fromJson(await session.openLocalHistory(await file.readAsBytes()));
    } on VaultException {
      // File của kho khác hoặc bị hỏng: bắt đầu lại, máy chủ còn bản của nó.
    } on FileSystemException {
      // Không đọc được thì dùng danh sách trống.
    }
    _loadedFor = session.vaultId;
  }

  Future<void> _save(VaultSession session) async =>
      VaultStorage.writeAtomic(file, await session.sealLocalHistory(_history.toJson()));

  /// Ghi sự kiện mới. Trả về `true` khi đã nằm trong file.
  Future<bool> record(VaultSession session, List<UnlockEvent> added) => _locked(() async {
        if (session.isClosed) return false;
        await _ensureLoaded(session);
        _history = _history.record(added);
        try {
          await _save(session);
          return true;
        } on Object {
          return false;
        }
      });

  /// Lần gửi kế tiếp gửi lại toàn bộ lịch sử đang giữ.
  Future<void> resendAll(VaultSession session) => _locked(() async {
        if (session.isClosed) return;
        await _ensureLoaded(session);
        _history = _history.resend();
        try {
          await _save(session);
        } on Object {
          // Chưa ghi được file thì vẫn gửi lại trong lần chạy này.
        }
      });

  /// Gửi các sự kiện chưa gửi. Lỗi mạng thì ném ra, phần chưa gửi được giữ cho lần sau.
  Future<void> push(VaultSession session, UnlockRemote remote) => _locked(() async {
        if (session.isClosed) return;
        await _ensureLoaded(session);
        await _pushUnsent(session, remote);
      });

  /// Gửi phần còn thiếu rồi tải lịch sử của mọi thiết bị.
  Future<void> refresh(VaultSession session, UnlockRemote remote) => _locked(() async {
        if (session.isClosed) return;
        await _ensureLoaded(session);
        await _pushUnsent(session, remote);
        final downloaded = <UnlockEvent>[];
        final known = {for (final e in _history.events) e.id};
        for (final sealed in await remote.fetchUnlockEvents()) {
          if (known.contains(sealed.id) || session.isClosed) continue; // đã có thì không giải mã lại
          try {
            final event = UnlockEvent.fromJson(sealed.id, await session.openUnlockEvent(sealed.id, sealed.blob));
            if (event != null) downloaded.add(event);
          } on VaultException {
            // Một dòng không giải mã được (khóa cũ, bị sửa) thì bỏ dòng đó.
          }
        }
        if (downloaded.isEmpty || session.isClosed) return;
        _history = _history.addRemote(downloaded);
        await _save(session);
      });

  Future<void> _pushUnsent(VaultSession session, UnlockRemote remote) async {
    final waiting = [for (final e in _history.events.reversed) if (_history.unsent.contains(e.id)) e];
    for (var i = 0; i < waiting.length && !session.isClosed; i += UnlockRemote.maxPush) {
      final chunk = waiting.sublist(i, i + UnlockRemote.maxPush > waiting.length ? waiting.length : i + UnlockRemote.maxPush);
      await remote.pushUnlockEvents([
        for (final e in chunk) SealedUnlockEvent(e.id, await session.sealUnlockEvent(e.id, e.toJson())),
      ]);
      _history = _history.markSent([for (final e in chunk) e.id]);
      if (!session.isClosed) await _save(session);
    }
  }

  /// Khóa kho: bỏ bản rõ trong bộ nhớ.
  void forget() {
    _history = const UnlockHistory();
    _loadedFor = null;
  }

  /// Xóa kho: xóa cả file.
  Future<void> delete() => _locked(() async {
        forget();
        for (final f in [file, File('${file.path}.bak'), File('${file.path}.tmp')]) {
          if (await f.exists()) await f.delete();
        }
      });
}
