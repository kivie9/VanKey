import 'dart:convert';
import 'dart:io';

import 'sync_service.dart';

/// Trạng thái đồng bộ lưu trên máy (`sync_state.json`): bản gốc để gộp ba chiều, phiên bản từng mục, lần đồng bộ cuối.
///
/// Mất hoặc hỏng file chỉ khiến lần đồng bộ sau gộp không có gốc, không mất dữ liệu; vì vậy mọi lỗi đọc ghi đều được
/// nuốt và trả về trạng thái rỗng.
final class SyncStateFile {
  SyncStateFile(this.file);

  final File file;

  Future<({SyncState state, DateTime? lastSync})> load() async {
    try {
      if (!await file.exists()) return (state: const SyncState(), lastSync: null);
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final b = j['base'];
      final revs = j['revs'];
      final t = j['lastSync'];
      return (
        state: SyncState(
          baseBytes: b is String ? base64Decode(b) : null,
          remoteVersion: j['version'] as String?,
          revs: revs is Map ? {for (final e in revs.entries) '${e.key}': e.value as int} : const {},
          since: (j['since'] as int?) ?? 0,
        ),
        lastSync: t is String ? DateTime.tryParse(t) : null,
      );
    } on Object {
      return (state: const SyncState(), lastSync: null);
    }
  }

  Future<void> save(SyncState state, {DateTime? lastSync}) async {
    try {
      await file.writeAsString(
        jsonEncode({
          if (state.baseBytes != null) 'base': base64Encode(state.baseBytes!),
          'version': state.remoteVersion,
          if (state.since > 0) 'since': state.since,
          if (state.revs.isNotEmpty) 'revs': state.revs,
          if (lastSync != null) 'lastSync': lastSync.toUtc().toIso8601String(),
        }),
        flush: true,
      );
    } on Object {
      // Mất trạng thái chỉ khiến lần sau gộp không có gốc, không mất dữ liệu.
    }
  }

  Future<void> delete() async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // bỏ qua
    }
  }
}
