import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import '../vault/merge.dart';
import '../vault/models.dart';
import '../vault/record_codec.dart';
import '../vault/slots_mac.dart';
import '../vault/vault_file.dart';
import '../vault/vault_session.dart';
import 'account_api.dart';
import 'sync_provider.dart';
import 'sync_service.dart';

/// Thông tin chung của kho trên máy chủ.
final class RemoteVaultInfo {
  const RemoteVaultInfo({required this.vaultId, required this.header, required this.headerVersion, required this.keyEpoch, required this.seq});
  final String vaultId;

  /// Header của file `.vkv` (khe khóa đã bọc).
  final Map<String, dynamic> header;
  final int headerVersion;
  final int keyEpoch;

  /// Số thứ tự của lần ghi gần nhất.
  final int seq;
}

final class RemoteRecord {
  const RemoteRecord({required this.id, required this.rev, required this.seq, required this.blob});
  final String id;
  final int rev;
  final int seq;
  final Uint8List blob;
}

final class RecordPage {
  const RecordPage({required this.records, required this.next, required this.more, this.resetPending});

  /// Yêu cầu đặt lại mật khẩu đang chờ của tài khoản, nếu có.
  final ResetPending? resetPending;
  final List<RemoteRecord> records;

  /// Giá trị `since` cho trang sau (và cho lần đồng bộ sau).
  final int next;
  final bool more;
}

final class RecordChange {
  const RecordChange({required this.id, required this.expectedRev, required this.blob});
  final String id;

  /// 0 = chỉ tạo mới.
  final int expectedRev;
  final Uint8List blob;
}

final class RecordResult {
  const RecordResult({required this.id, required this.ok, required this.rev});
  final String id;
  final bool ok;
  final int rev;
}

/// Nơi đồng bộ lưu **từng mục một dòng** (máy chủ VanKey). Chỉ thấy byte đã mã hóa.
abstract interface class RecordStore implements SyncBackend {
  /// `null` nếu chưa có kho.
  Future<RemoteVaultInfo?> fetchVault();

  /// Tạo kho trống. Đã có kho → [SyncConflictException].
  Future<void> createVault(Map<String, dynamic> header);

  /// Thay header, chỉ khi đang ở đúng [expectedVersion]; lệch → [SyncConflictException].
  Future<void> updateHeader(Map<String, dynamic> header, int expectedVersion);

  Future<RecordPage> changes(int since);

  /// Ghi tối đa [RecordSyncService.maxChanges] dòng; mỗi dòng tự thành công hoặc xung đột.
  Future<List<RecordResult>> push(int keyEpoch, List<RecordChange> changes);
}

/// Đồng bộ theo từng mục (`docs/technical/sync.md`): tải phần đổi → ghép lên bản gốc → [mergeVaults] →
/// chỉ gửi những dòng khác với máy chủ, lặp lại nếu có máy khác ghi chen.
///
/// Trạng thái [SyncState]: `baseBytes` là ảnh chụp (đã mã hóa) của **dữ liệu trên máy chủ** mà ta biết, `revs` là
/// phiên bản từng dòng, `since` là mốc đã tải tới.
final class RecordSyncService {
  RecordSyncService(this.store, {this.maxAttempts = 5, this.networkRetries = 3, Future<void> Function(Duration)? delay})
      : _delay = delay ?? Future.delayed;

  final RecordStore store;
  final int maxAttempts;
  final int networkRetries;
  final Future<void> Function(Duration) _delay;

  /// Khớp giới hạn của máy chủ (`server/src/handler.ts`).
  static const maxChanges = 20;
  static const maxChangesBytes = 2 * 1024 * 1024;
  static const maxRecordBytes = 256 * 1024;
  static const _maxPages = 10000;

  Future<T> _withRetry<T>(Future<T> Function() op) async {
    var wait = SyncService.initialRetryWait;
    for (var i = 0;; i++) {
      try {
        return await op();
      } on SyncNetworkException {
        if (i >= networkRetries) rethrow;
        await _delay(wait);
        wait *= 2;
      }
    }
  }

  static bool _sameContent(Map<String, dynamic>? a, Map<String, dynamic>? b) => a != null && b != null && jsonEncode(a) == jsonEncode(b);

  static bool _sameData(VaultData a, VaultData b) {
    final x = VaultRecords.split(a), y = VaultRecords.split(b);
    return x.length == y.length && x.keys.every((k) => _sameContent(x[k], y[k]));
  }

  static bool _sameOrder(List<String> a, List<String> b) => a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((e) => e);

  /// Máy này không đổi danh sách nhóm so với bản gốc thì theo thứ tự của máy chủ. Nếu không, hai máy có thứ tự
  /// khác nhau sẽ thay nhau ghi đè mãi.
  static VaultData _orderGroups(VaultData merged, VaultData local, VaultData remote, VaultData? base) {
    if (base == null || !_sameOrder(local.groups, base.groups)) return merged;
    final groups = [
      ...remote.groups,
      for (final g in merged.groups)
        if (!remote.groups.contains(g)) g,
    ];
    return merged.copyWith(groups: groups);
  }

  static bool _hasRetiredKeys(Object? meta) => meta is Map && VaultData.retiredKeys.any(meta.containsKey);

  /// `stale`: ảnh chụp còn khóa đã bỏ, tức dòng `meta` trên máy chủ cần được ghi lại cho sạch.
  Future<(VaultData?, bool stale)> _decodeBase(VaultSession session, Uint8List? bytes) async {
    if (bytes == null) return (null, false);
    try {
      final payload = (await session.decryptRemote(bytes)).$2;
      return (VaultData.fromJson(payload), _hasRetiredKeys(payload));
    } on VaultException {
      return (null, false); // gốc không dùng được: gộp không có gốc
    }
  }

  Future<SyncOutcome> sync({required VaultSession session, required VaultData local, SyncState state = const SyncState()}) async {
    final original = local;
    final conflicts = <String, ItemConflict>{};
    var uploaded = false;
    var cleanMeta = false;
    var untrustedSlots = false;
    ResetPending? resetPending;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      var info = await _withRetry(store.fetchVault);
      if (info == null) {
        try {
          await _withRetry(() => store.createVault(session.serverHeaderJson));
        } on SyncConflictException {
          continue;
        }
        info = await _withRetry(store.fetchVault);
        if (info == null) throw const SyncNetworkException('máy chủ chưa tạo được kho');
        state = SyncState(baseBytes: state.baseBytes); // kho mới trên máy chủ: tải lại từ đầu
        uploaded = true;
      }
      if (info.vaultId != session.vaultId) throw const CorruptVaultException('bản trên máy chủ thuộc kho khác');
      final remoteHeader = VaultHeader.fromJson(info.header);

      // Bản gốc để gộp ba chiều, đọc TRƯỚC khi nhận khe khóa mới.
      final (base, staleBase) = await _decodeBase(session, state.baseBytes);
      cleanMeta = cleanMeta || staleBase;

      // `seq` lùi: kho trên máy chủ đã được tạo lại. Không còn bản gốc dùng được thì cũng tải lại từ đầu.
      final restart = info.seq < state.since || (state.since > 0 && base == null);
      var since = restart ? 0 : state.since;
      final revs = <String, int>{if (!restart) ...state.revs};
      final view = since > 0 ? VaultRecords.split(base!) : <String, Map<String, dynamic>>{};
      // Dòng "meta" chỉ có trong `view` khi máy chủ thật sự có dòng đó.
      if (!revs.containsKey(VaultRecords.metaId)) view.remove(VaultRecords.metaId);

      for (var page = 0;; page++) {
        if (page >= _maxPages) throw const SyncNetworkException('máy chủ trả về quá nhiều trang');
        final from = since;
        final p = await _withRetry(() => store.changes(from));
        resetPending = p.resetPending;
        for (final r in p.records) {
          // Phiên bản lùi so với bản đã biết: máy chủ trả lại bản cũ, bỏ qua.
          if (r.rev < (revs[r.id] ?? 0)) continue;
          // Một dòng không giải mã được thì dừng cả lần đồng bộ, không bỏ qua.
          final content = await session.openRecord(r.id, r.blob, info.keyEpoch);
          VaultRecords.check(r.id, content);
          if (r.id == VaultRecords.metaId && _hasRetiredKeys(content['meta'])) cleanMeta = true;
          view[r.id] = content;
          revs[r.id] = r.rev;
        }
        if (p.next < since) throw const SyncNetworkException('máy chủ trả về mốc đồng bộ không hợp lệ');
        since = p.next;
        if (!p.more) break;
      }

      final slots = await session.adoptSlotsFrom(remoteHeader);
      untrustedSlots = slots == SlotsSync.untrusted;
      if (slots == SlotsSync.push) {
        try {
          final version = info.headerVersion;
          await _withRetry(() => store.updateHeader(session.serverHeaderJson, version));
          uploaded = true;
        } on SyncConflictException {
          continue;
        }
      }

      final remote = VaultRecords.join(view);
      final r = mergeVaults(local: local, remote: remote, base: base);
      for (final c in r.conflicts) {
        conflicts[c.id] = c;
      }
      final merged = _orderGroups(r.merged, local, remote, base);

      final wanted = VaultRecords.split(merged);
      final pending = <RecordChange>[];
      for (final e in wanted.entries) {
        // So qua cùng một lớp kiểu để thứ tự khóa trong JSON không làm hai bản giống nhau thành khác.
        final current = view[e.key];
        final rewrite = cleanMeta && e.key == VaultRecords.metaId;
        if (!rewrite && current != null && _sameContent(VaultRecords.split(VaultRecords.join({e.key: current}))[e.key], e.value)) continue;
        final blob = await session.sealRecord(e.key, e.value, info.keyEpoch);
        if (blob.length > maxRecordBytes) throw const InvalidInputException('một mục quá lớn so với giới hạn của máy chủ');
        pending.add(RecordChange(id: e.key, expectedRev: revs[e.key] ?? 0, blob: blob));
      }

      var lost = false;
      for (var start = 0; start < pending.length;) {
        var end = start, size = 0;
        while (end < pending.length && end - start < maxChanges && (end == start || size + pending[end].blob.length <= maxChangesBytes)) {
          size += pending[end].blob.length;
          end++;
        }
        final chunk = pending.sublist(start, end);
        final List<RecordResult> results;
        try {
          results = await _withRetry(() => store.push(info!.keyEpoch, chunk));
        } on SyncConflictException {
          lost = true; // kho vừa đổi đời khóa: tải lại thông tin kho rồi thử lại
          break;
        }
        for (final res in results) {
          if (res.ok) {
            view[res.id] = wanted[res.id]!;
            revs[res.id] = res.rev;
            uploaded = true;
            if (res.id == VaultRecords.metaId) cleanMeta = false;
          } else {
            lost = true;
          }
        }
        start = end;
      }

      // Ảnh chụp dữ liệu máy chủ, mã hóa mà KHÔNG đụng vào `session.payload` (app có thể đang lưu kho cùng lúc).
      final next = SyncState(baseBytes: await session.encryptSnapshot(VaultRecords.join(view).toJson()), revs: revs, since: since);
      if (lost) {
        // Có máy khác ghi chen: giữ phần đã gộp, tải phần mới rồi gộp lại.
        local = merged;
        state = next;
        continue;
      }
      session.payload = merged.toJson();
      return SyncOutcome(
        data: merged,
        state: next,
        conflicts: conflicts.values.toList()..sort((a, b) => a.id.compareTo(b.id)),
        uploaded: uploaded,
        changedLocal: !_sameData(original, merged),
        untrustedSlots: untrustedSlots,
        resetPending: resetPending,
      );
    }
    throw const SyncNetworkException('không đồng bộ được sau nhiều lần thử (máy khác liên tục ghi)');
  }
}

/// Bản trong bộ nhớ để test: cư xử như máy chủ thật, kèm cách giả lập lỗi.
final class FakeRecordStore implements RecordStore {
  FakeRecordStore({this.name = 'fake-records', this.pageSize = 100});

  @override
  final String name;
  final int pageSize;

  RemoteVaultInfo? info;
  final Map<String, RemoteRecord> records = {};

  bool offline = false;

  /// Số lần gửi kế tiếp sẽ bị lỗi mạng.
  int failPushes = 0;

  /// Chạy một lần, ngay trước khi nhận lần gửi kế tiếp (giả lập máy khác ghi chen vào).
  Future<void> Function()? beforePush;

  /// Mọi id đã được gửi lên thành công, theo thứ tự.
  final List<String> written = [];

  void _online() {
    if (offline) throw const SyncNetworkException('offline');
  }

  @override
  Future<RemoteVaultInfo?> fetchVault() async {
    _online();
    return info;
  }

  @override
  Future<void> createVault(Map<String, dynamic> header) async {
    _online();
    if (info != null) throw const SyncConflictException();
    info = RemoteVaultInfo(vaultId: header['vaultId'] as String, header: _copy(header), headerVersion: 1, keyEpoch: 1, seq: 0);
  }

  @override
  Future<void> updateHeader(Map<String, dynamic> header, int expectedVersion) async {
    _online();
    final i = info!;
    if (i.headerVersion != expectedVersion) throw const SyncConflictException();
    info = RemoteVaultInfo(vaultId: i.vaultId, header: _copy(header), headerVersion: i.headerVersion + 1, keyEpoch: i.keyEpoch, seq: i.seq);
  }

  @override
  Future<RecordPage> changes(int since) async {
    _online();
    final all = records.values.where((r) => r.seq > since).toList()..sort((a, b) => a.seq.compareTo(b.seq));
    final page = all.take(pageSize).toList();
    return RecordPage(records: page, next: page.isEmpty ? since : page.last.seq, more: all.length > page.length);
  }

  @override
  Future<List<RecordResult>> push(int keyEpoch, List<RecordChange> changes) async {
    _online();
    final hook = beforePush;
    if (hook != null) {
      beforePush = null;
      await hook();
    }
    if (failPushes > 0) {
      failPushes--;
      throw const SyncNetworkException('mất mạng giữa chừng');
    }
    final out = <RecordResult>[];
    for (final c in changes) {
      final current = records[c.id]?.rev ?? 0;
      if (current != c.expectedRev || keyEpoch != info!.keyEpoch) {
        out.add(RecordResult(id: c.id, ok: false, rev: current));
        continue;
      }
      final i = info!;
      info = RemoteVaultInfo(vaultId: i.vaultId, header: i.header, headerVersion: i.headerVersion, keyEpoch: i.keyEpoch, seq: i.seq + 1);
      records[c.id] = RemoteRecord(id: c.id, rev: current + 1, seq: i.seq + 1, blob: Uint8List.fromList(c.blob));
      written.add(c.id);
      out.add(RecordResult(id: c.id, ok: true, rev: current + 1));
    }
    return out;
  }

  static Map<String, dynamic> _copy(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;
}
