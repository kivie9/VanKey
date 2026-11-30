import 'dart:convert';

import 'constants.dart';
import 'i18n.dart';
import 'secure_prefs.dart';

/// Một lần nhập sai khi kho đang khóa, chưa ghi được vào lịch sử (lịch sử nằm trong kho đã mã hóa).
typedef PendingFailure = ({DateTime at, String method});

/// Làm chậm khi nhập sai mật khẩu liên tiếp, và giữ tạm các lần nhập sai cho tới lần mở khóa kế tiếp.
///
/// Chỉ chặn ở giao diện, không thay thế độ khó của Argon2id. Mọi thứ được cất trong kho khóa của hệ điều hành để tắt
/// app mở lại không được đếm lại từ đầu.
final class UnlockGuard {
  UnlockGuard({this._prefs = const SecurePrefs(), DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SecurePrefs _prefs;
  final DateTime Function() _now;

  static const failuresKey = 'vault.unlock.failures';
  static const pendingKey = 'vault.unlock.pending';
  static const maxPending = 50;

  int _failures = 0;
  DateTime? _blockedUntil;
  List<PendingFailure> _pending = [];

  int get failures => _failures;
  DateTime? get blockedUntil => _blockedUntil;

  /// Các lần nhập sai đang giữ tạm, cũ nhất trước.
  List<PendingFailure> get pending => List.unmodifiable(_pending);

  Future<void> load() async {
    await _loadFailures();
    await _loadPending();
  }

  Future<void> _loadFailures() async {
    final raw = await _prefs.read(failuresKey);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final n = j['n'];
      if (n is int && n > 0) _failures = n;
      final until = j['until'];
      final t = until is String ? DateTime.tryParse(until) : null;
      // Không tin thời điểm quá xa trong tương lai (đồng hồ máy bị chỉnh lùi rồi chỉnh lại): giới hạn ở mức chờ tối đa.
      final cap = _now().add(const Duration(seconds: LockPolicy.maxWaitSeconds));
      if (t != null) _blockedUntil = t.isAfter(cap) ? cap : t;
    } on Object {
      // Dữ liệu hỏng thì bỏ qua.
    }
  }

  Future<void> _saveFailures() => _prefs.write(
    failuresKey,
    _failures == 0 && _blockedUntil == null
        ? null
        : jsonEncode({'n': _failures, 'until': _blockedUntil?.toUtc().toIso8601String()}),
  );

  /// Lời báo nếu đang phải chờ vì nhập sai nhiều lần.
  String? blockedMessage() {
    final wait = _blockedUntil?.difference(_now());
    if (wait == null || wait.isNegative) return null;
    return tr('Nhập sai nhiều lần. Thử lại sau {p0} giây.', {'p0': wait.inSeconds + 1});
  }

  /// Thêm một lần nhập sai. Trả lời báo nếu từ giờ phải chờ.
  Future<String?> countFailure() async {
    String? message;
    if (++_failures >= LockPolicy.freeAttempts) {
      final secs = LockPolicy.waitSecondsAfter(_failures);
      _blockedUntil = _now().add(Duration(seconds: secs));
      message = tr('Sai mật khẩu. Chờ {p0} giây trước khi thử lại.', {'p0': secs});
    }
    await _saveFailures();
    return message;
  }

  /// Nhập đúng: xóa bộ đếm.
  Future<void> reset() async {
    if (_failures == 0 && _blockedUntil == null) return;
    _failures = 0;
    _blockedUntil = null;
    await _saveFailures();
  }

  // ---- Các lần nhập sai chờ ghi vào lịch sử ----

  Future<void> rememberFailure(String method) async {
    final all = [..._pending, (at: _now(), method: method)];
    _pending = all.length > maxPending ? all.sublist(all.length - maxPending) : all;
    await _prefs.write(
      pendingKey,
      jsonEncode([
        for (final f in _pending) {'at': f.at.toUtc().toIso8601String(), 'method': f.method},
      ]),
    );
  }

  Future<void> _loadPending() async {
    _pending = [];
    final raw = await _prefs.read(pendingKey);
    if (raw == null) return;
    try {
      for (final e in jsonDecode(raw) as List) {
        final m = e as Map<String, dynamic>;
        final at = DateTime.tryParse(m['at'] as String);
        if (at != null) _pending.add((at: at, method: m['method'] as String));
      }
    } on Object {
      // Dữ liệu hỏng thì bỏ qua.
    }
  }

  /// Lấy ra các lần nhập sai đang giữ trong bộ nhớ. Bản đã cất vẫn còn tới khi gọi [clearStoredPending].
  List<PendingFailure> takePending() {
    final out = _pending;
    _pending = [];
    return out;
  }

  /// Xóa bản đã cất của các lần nhập sai (sau khi chúng đã nằm trong lịch sử). Có lần nhập sai mới trong lúc chờ (khóa
  /// lại rồi gõ sai) thì giữ nguyên.
  Future<void> clearStoredPending() async {
    if (_pending.isNotEmpty) return;
    await _prefs.delete(pendingKey);
  }

  /// Xóa kho: bỏ hết bộ đếm và các lần nhập sai đang giữ.
  Future<void> clearAll() async {
    _failures = 0;
    _blockedUntil = null;
    await _saveFailures();
    _pending = [];
    await _prefs.delete(pendingKey);
  }
}
