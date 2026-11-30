import 'dart:typed_data';

import '../crypto/csprng.dart';
import '../crypto/kdf.dart';
import '../crypto/keyslot.dart';
import '../crypto/recovery_key.dart';
import '../errors.dart';
import 'record_codec.dart';
import 'vault_file.dart';

/// Phiên làm việc với một kho đã mở: giữ vault key trong bộ nhớ và cho phép lưu lại.
///
/// Dữ liệu ([payload]) ở dạng JSON thô; lớp kiểu (`VaultData`) bọc bên ngoài.
/// Gọi [close] khi khóa app để ghi đè vault key (mức cố gắng tối đa, Dart có bộ thu gom rác).
final class VaultSession {
  VaultSession._(this._header, this._vaultKey, this.payload, this._slots, this._random);

  VaultHeader _header;
  final Uint8List _vaultKey;
  final KeySlots _slots;
  final RandomSource? _random;
  bool _closed = false;

  /// Dữ liệu kho (JSON). Người gọi sửa trực tiếp rồi gọi [save].
  Map<String, dynamic> payload;

  /// Chạy [op] với **bản sao** vault key. Mọi thao tác bất đồng bộ phải đi qua đây: [close] ghi đè 0 lên vault key,
  /// nên thao tác đang chạy dở mà đọc thẳng khóa sẽ mã hóa bằng khóa rỗng và ghi ra file không bao giờ mở được.
  Future<T> _withKey<T>(Future<T> Function(Uint8List key) op) async {
    _ensureOpen();
    final copy = Uint8List.fromList(_vaultKey);
    try {
      return await op(copy);
    } finally {
      copy.fillRange(0, copy.length, 0);
    }
  }

  /// Khóa dẫn xuất từ vault key, tính một lần cho mỗi mục đích. Đồng bộ mã hóa và giải mã từng bản ghi, nên tính
  /// lại mỗi lần là hàng nghìn phép HKDF thừa với kho lớn. Chỉ giữ byte (không giữ Future): phiên được gửi sang
  /// isolate khi đổi mật khẩu.
  final Map<String, Uint8List> _derived = {};

  Future<Uint8List> _subKey(String info) async {
    final cached = _derived[info];
    if (cached != null) return Uint8List.fromList(cached);
    final key = await _withKey((k) => RecordCodec.deriveKey(k, info: info));
    _ensureOpen(); // phiên có thể đã đóng trong lúc chờ
    _derived[info] = key;
    return Uint8List.fromList(key);
  }

  void _dropSubKeys() {
    for (final key in _derived.values) {
      key.fillRange(0, key.length, 0);
    }
    _derived.clear();
  }

  VaultHeader get header => _header;
  String get vaultId => _header.vaultId;
  bool get isClosed => _closed;

  static KeySlots _makeSlots(Kdf kdf, RandomSource? random) => KeySlots(kdf: kdf, random: random);

  /// Tạo kho mới. Trả về phiên và **recovery key** (hiển thị đúng một lần cho người dùng lưu lại).
  static Future<(VaultSession, RecoveryKey)> create({
    required String passphrase,
    Map<String, dynamic>? initialPayload,
    Argon2Params params = Argon2Params.standard,
    Kdf kdf = const Kdf(),
    RandomSource? random,
  }) async {
    final rnd = random ?? Csprng();
    final slots = _makeSlots(kdf, rnd);
    final vaultKey = rnd.bytes(32);
    final vaultId = uuidV4(rnd);
    final recovery = RecoveryKey.generate(rnd);
    final passSlot = await slots.createPassphrase(vaultKey: vaultKey, vaultId: vaultId, passphrase: passphrase, params: params);
    final recSlot = await slots.createRecovery(vaultKey: vaultKey, vaultId: vaultId, recoveryKey: recovery);
    final header = VaultHeader(
      vaultId: vaultId,
      revision: 0,
      updatedAt: DateTime.now().toUtc(),
      slots: [passSlot, recSlot],
    );
    return (VaultSession._(header, vaultKey, initialPayload ?? <String, dynamic>{}, slots, rnd), recovery);
  }

  static Future<VaultSession> openWithPassphrase(
    Uint8List fileBytes,
    String passphrase, {
    Kdf kdf = const Kdf(),
    RandomSource? random,
  }) async {
    final file = VaultFileCodec.parse(fileBytes);
    final slots = _makeSlots(kdf, random);
    return _finishOpen(file, await _unwrapPassphrase(file.header, slots, passphrase), slots, random);
  }

  static Future<VaultSession> openWithRecoveryKey(
    Uint8List fileBytes,
    RecoveryKey recoveryKey, {
    Kdf kdf = const Kdf(),
    RandomSource? random,
  }) async {
    final file = VaultFileCodec.parse(fileBytes);
    final slots = _makeSlots(kdf, random);
    return _finishOpen(file, await _unwrapRecovery(file.header, slots, recoveryKey), slots, random);
  }

  /// Mở từ **header** tải về từ máy chủ (đồng bộ theo từng mục). [payload] còn trống: gọi đồng bộ để lấy dữ liệu.
  static Future<VaultSession> openHeaderWithPassphrase(
    Map<String, dynamic> headerJson,
    String passphrase, {
    Kdf kdf = const Kdf(),
    RandomSource? random,
  }) async {
    final header = VaultHeader.fromJson(headerJson);
    final slots = _makeSlots(kdf, random);
    return VaultSession._(header, await _unwrapPassphrase(header, slots, passphrase), <String, dynamic>{}, slots, random);
  }

  static Future<VaultSession> openHeaderWithRecoveryKey(
    Map<String, dynamic> headerJson,
    RecoveryKey recoveryKey, {
    Kdf kdf = const Kdf(),
    RandomSource? random,
  }) async {
    final header = VaultHeader.fromJson(headerJson);
    final slots = _makeSlots(kdf, random);
    return VaultSession._(header, await _unwrapRecovery(header, slots, recoveryKey), <String, dynamic>{}, slots, random);
  }

  static Future<Uint8List> _unwrapPassphrase(VaultHeader header, KeySlots slots, String passphrase) async {
    for (final s in header.slots.where((s) => s.type == KeySlotType.passphrase)) {
      try {
        return await slots.unwrapWithPassphrase(s, header.vaultId, passphrase);
      } on AuthenticationFailedException {
        continue;
      }
    }
    throw const AuthenticationFailedException();
  }

  static Future<Uint8List> _unwrapRecovery(VaultHeader header, KeySlots slots, RecoveryKey recoveryKey) async {
    for (final s in header.slots.where((s) => s.type == KeySlotType.recovery)) {
      try {
        return await slots.unwrapWithRecovery(s, header.vaultId, recoveryKey);
      } on AuthenticationFailedException {
        continue;
      }
    }
    throw const AuthenticationFailedException();
  }

  /// Mở bằng vault key đã có sẵn (đã cất trong Keystore ở chế độ "Không tự khóa"): bỏ qua Argon2id nên mở gần như tức thì.
  /// Khóa không khớp (kho đã xoay khóa) → [AuthenticationFailedException].
  static Future<VaultSession> openWithKey(Uint8List fileBytes, Uint8List vaultKey, {Kdf kdf = const Kdf(), RandomSource? random}) async {
    if (vaultKey.length != 32) throw const AuthenticationFailedException();
    final file = VaultFileCodec.parse(fileBytes);
    return _finishOpen(file, Uint8List.fromList(vaultKey), _makeSlots(kdf, random), random);
  }

  /// Bản sao vault key để cất vào kho khóa của hệ điều hành. Người gọi tự xóa bản sao khi dùng xong.
  Uint8List exportKey() {
    _ensureOpen();
    return Uint8List.fromList(_vaultKey);
  }

  static Future<VaultSession> _finishOpen(ParsedVaultFile file, Uint8List key, KeySlots slots, RandomSource? random) async {
    try {
      final payload = await VaultFileCodec.decrypt(file, key);
      return VaultSession._(file.header, key, payload, slots, random);
    } catch (_) {
      key.fillRange(0, key.length, 0);
      rethrow;
    }
  }

  Map<String, dynamic> _bumped() => {..._header.extra, 'slotsRev': _header.slotsRev + 1};

  /// Giải mã bản kho từ máy khác (cùng kho) bằng khóa đang giữ. Dùng khi đồng bộ.
  /// Sai kho → [CorruptVaultException]; khóa đã bị xoay hoặc file bị sửa → [AuthenticationFailedException].
  Future<(VaultHeader, Map<String, dynamic>)> decryptRemote(Uint8List fileBytes) async {
    _ensureOpen();
    final file = VaultFileCodec.parse(fileBytes);
    if (file.header.vaultId != vaultId) throw const CorruptVaultException('bản trên máy chủ thuộc kho khác');
    return (file.header, await _withKey((key) => VaultFileCodec.decrypt(file, key)));
  }

  /// Mã hóa một bản ghi của đồng bộ theo từng mục.
  Future<Uint8List> sealRecord(String recordId, Map<String, dynamic> content, int keyEpoch) async {
    _ensureOpen();
    return RecordCodec.seal(
      recordKey: await _subKey(RecordCodec.keyInfo),
      vaultId: vaultId,
      recordId: recordId,
      keyEpoch: keyEpoch,
      content: content,
      random: _random,
    );
  }

  Future<Map<String, dynamic>> openRecord(String recordId, Uint8List blob, int keyEpoch) async {
    _ensureOpen();
    return RecordCodec.open(
      recordKey: await _subKey(RecordCodec.keyInfo),
      vaultId: vaultId,
      recordId: recordId,
      keyEpoch: keyEpoch,
      blob: blob,
    );
  }

  // ---- Lịch sử mở khóa (khóa riêng, không đụng dữ liệu kho) ----

  /// Id của file lịch sử trên máy. Có `#` nên không trùng id sự kiện nào máy chủ nhận.
  static const _localHistoryId = '#local';

  Future<Uint8List> sealUnlockEvent(String id, Map<String, dynamic> content) async {
    _ensureOpen();
    return RecordCodec.seal(
      recordKey: await _subKey(RecordCodec.unlockInfo),
      info: RecordCodec.unlockInfo,
      vaultId: vaultId,
      recordId: id,
      keyEpoch: 0,
      content: content,
      random: _random,
    );
  }

  Future<Map<String, dynamic>> openUnlockEvent(String id, Uint8List blob) async {
    _ensureOpen();
    return RecordCodec.open(
      recordKey: await _subKey(RecordCodec.unlockInfo),
      info: RecordCodec.unlockInfo,
      vaultId: vaultId,
      recordId: id,
      keyEpoch: 0,
      blob: blob,
    );
  }

  Future<Uint8List> sealLocalHistory(Map<String, dynamic> content) => sealUnlockEvent(_localHistoryId, content);

  Future<Map<String, dynamic>> openLocalHistory(Uint8List blob) => openUnlockEvent(_localHistoryId, blob);

  /// Mã hóa [data] thành một file kho mà **không** đổi [payload] hay `revision` của phiên.
  Future<Uint8List> encryptSnapshot(Map<String, dynamic> data) async {
    return _withKey((key) => VaultFileCodec.encode(header: _header, vaultKey: key, payload: data, random: _random));
  }

  /// Nhận các khe khóa từ bản từ xa nếu chúng mới hơn (đã đổi mật khẩu/mã khôi phục ở máy khác).
  /// [includeSame]: nhận cả khi cùng phiên bản (hai máy đổi riêng rẽ). Chỉ dùng sau khi đã kiểm tra bản từ xa
  /// bọc đúng vault key này.
  void adoptSlotsFrom(VaultHeader remote, {bool includeSame = false}) {
    _ensureOpen();
    if (remote.slotsRev > _header.slotsRev || (includeSame && remote.slotsRev == _header.slotsRev)) {
      _header = _header.copyWith(slots: remote.slots, unknownSlots: remote.unknownSlots, extra: {..._header.extra, 'slotsRev': remote.slotsRev});
    }
  }

  int get slotsRev => _header.slotsRev;

  void _ensureOpen() {
    if (_closed) throw const InvalidInputException('phiên đã đóng');
  }

  /// Mã hóa và trả về byte của file kho. Tăng `revision`, nonce luôn mới.
  Future<Uint8List> save() async {
    _ensureOpen();
    _header = _header.copyWith(revision: _header.revision + 1, updatedAt: DateTime.now().toUtc());
    return _withKey((key) => VaultFileCodec.encode(header: _header, vaultKey: key, payload: payload, random: _random));
  }

  /// Đổi passphrase: chỉ bọc lại vault key, không mã hóa lại dữ liệu.
  Future<void> changePassphrase(String newPassphrase, {Argon2Params params = Argon2Params.standard}) async {
    _ensureOpen();
    final fresh = await _withKey((key) => _slots.createPassphrase(
          vaultKey: key,
          vaultId: vaultId,
          passphrase: newPassphrase,
          params: params,
        ));
    _header = _header.copyWith(
      slots: [
        for (final s in _header.slots)
          if (s.type != KeySlotType.passphrase) s,
        fresh,
      ],
      extra: _bumped(),
    );
  }

  /// Tạo recovery key mới và **vô hiệu** recovery key cũ.
  Future<RecoveryKey> regenerateRecoveryKey() async {
    _ensureOpen();
    final rec = RecoveryKey.generate(_random);
    final fresh = await _withKey((key) => _slots.createRecovery(vaultKey: key, vaultId: vaultId, recoveryKey: rec));
    _header = _header.copyWith(
      slots: [
        for (final s in _header.slots)
          if (s.type != KeySlotType.recovery) s,
        fresh,
      ],
      extra: _bumped(),
    );
    return rec;
  }

  /// Xoay vault key (khi nghi lộ): sinh khóa mới, bọc lại bằng [passphrase] (có thể đổi sang passphrase mới)
  /// và một recovery key mới. Các khe và recovery key cũ **mất hiệu lực**; khi [save] dữ liệu được mã hóa bằng khóa mới.
  /// Thiết bị khác phải mở lại kho bằng passphrase hoặc recovery key mới.
  Future<RecoveryKey> rotateVaultKey({required String passphrase, Argon2Params params = Argon2Params.standard}) async {
    _ensureOpen();
    final fresh = (_random ?? Csprng()).bytes(32);
    final passSlot = await _slots.createPassphrase(vaultKey: fresh, vaultId: vaultId, passphrase: passphrase, params: params);
    final rec = RecoveryKey.generate(_random);
    final recSlot = await _slots.createRecovery(vaultKey: fresh, vaultId: vaultId, recoveryKey: rec);
    _vaultKey.setAll(0, fresh);
    _dropSubKeys();
    fresh.fillRange(0, fresh.length, 0);
    _header = _header.copyWith(slots: [passSlot, recSlot], extra: _bumped());
    return rec;
  }

  /// Ghi đè vault key và đánh dấu phiên đã đóng.
  void close() {
    _vaultKey.fillRange(0, _vaultKey.length, 0);
    _dropSubKeys();
    _closed = true;
  }
}
