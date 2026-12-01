import 'dart:convert';

import '../core/vault/models.dart' show ItemType;
import 'constants.dart';
import 'theme.dart' show accentColors;

enum GroupBy { group, type, none }

enum SortBy { name, updated, created }

/// Cài đặt của app trên máy này (file `settings.json`, không mã hóa, không đồng bộ).
///
/// Giá trị đọc từ file luôn được kiểm tra: giá trị lạ hoặc sai kiểu thì giữ mặc định, file hỏng thì dùng toàn bộ mặc
/// định. Không bao giờ chứa bí mật: mật khẩu, khóa và token nằm trong kho khóa của hệ điều hành.
final class AppSettings {
  /// Tự khóa sau bao nhiêu giây khi app ra nền (0 = ngay lập tức, [LockPolicy.never] = không tự khóa).
  int lockAfterSeconds = LockPolicy.defaultSeconds;

  /// light | dark | system. Mặc định sáng: giao diện tối gần đen khiến màn đầu khó nhìn với người mới.
  String themeMode = ThemeCode.light;

  /// system | vi | en
  String language = LangCode.system;

  /// Chỉ số trong [accentColors]: 1 = xanh của logo.
  int accent = 1;
  GroupBy groupBy = GroupBy.group;
  SortBy sortBy = SortBy.name;
  bool blockScreenshots = true;
  bool showLogos = true;

  /// Màu gán cho từng thẻ (tên thẻ -> ARGB). Thẻ chưa gán màu thì dùng màu mặc định theo tên.
  Map<String, int> tagColors = {};

  /// Thẻ tạo sẵn chưa gắn mục nào.
  List<String> extraTags = [];

  /// Loại mục vừa tạo gần nhất: lần sau chọn sẵn.
  ItemType lastType = ItemType.login;

  /// Nhắc nhở đã hoãn tới lúc nào (khóa nhắc nhở -> thời điểm).
  Map<String, DateTime> snoozed = {};

  /// Nơi đồng bộ đang dùng (`type`: folder | cloudflare | drive, cùng các thông tin không bí mật), hoặc `null`.
  Map<String, dynamic>? sync;

  /// Địa chỉ máy chủ như đã lưu: `''` = máy chủ VanKey, `null` = file cũ chưa có khóa này.
  String? serverUrl;

  /// Máy chủ đã từ chối phiên đăng nhập. Được lưu để màn khóa sau khi mở lại app vẫn cảnh báo đúng.
  bool sessionRejected = false;

  /// Mốc của các lời nhắc phòng quên mật khẩu (xem [PreventionPolicy]). Chỉ là thời điểm, không có bí mật.
  Map<String, DateTime> checks = {};

  /// Đọc từ nội dung file. Hỏng hoặc không phải JSON thì trả về mặc định.
  static AppSettings decode(String text) {
    final s = AppSettings();
    try {
      final j = jsonDecode(text);
      if (j is Map<String, dynamic>) s._read(j);
    } on Object {
      // Cài đặt hỏng thì dùng mặc định.
    }
    return s;
  }

  void _read(Map<String, dynamic> j) {
    final v = j[SettingsKey.lockAfter];
    if (v is int && v >= LockPolicy.never && v <= LockPolicy.maxAutoLockSeconds) lockAfterSeconds = v;
    final lg = j[SettingsKey.language];
    if (lg == LangCode.vi || lg == LangCode.en || lg == LangCode.system) language = lg as String;
    final t = j[SettingsKey.theme];
    if (ThemeCode.all.contains(t)) themeMode = t as String;
    final a = j[SettingsKey.accent];
    if (a is int && a >= 0 && a < accentColors.length) accent = a;
    final sc = j[SettingsKey.sync];
    if (sc is Map<String, dynamic>) sync = sc;
    if (j[SettingsKey.sessionRejected] case final bool b) sessionRejected = b;
    final su = j[SettingsKey.serverUrl];
    if (su is String) serverUrl = su;
    final sn = j[SettingsKey.snooze];
    if (sn is Map<String, dynamic>) {
      snoozed = {
        for (final e in sn.entries)
          if (e.value is String && DateTime.tryParse(e.value as String) != null)
            e.key: DateTime.parse(e.value as String),
      };
    }
    final ch = j[SettingsKey.checks];
    if (ch is Map<String, dynamic>) {
      checks = {
        for (final e in ch.entries)
          if (e.value is String && DateTime.tryParse(e.value as String) != null) e.key: DateTime.parse(e.value as String),
      };
    }
    final so = j[SettingsKey.sortBy];
    if (so is String) sortBy = SortBy.values.firstWhere((e) => e.name == so, orElse: () => SortBy.name);
    final lt = j[SettingsKey.lastType];
    if (lt is String) lastType = ItemType.fromName(lt);
    if (j[SettingsKey.showLogos] case final bool b) showLogos = b;
    if (j[SettingsKey.blockScreenshots] case final bool b) blockScreenshots = b;
    final et = j[SettingsKey.extraTags];
    if (et is List) extraTags = et.whereType<String>().toList();
    final tc = j[SettingsKey.tagColors];
    if (tc is Map) {
      tagColors = {
        for (final e in tc.entries)
          if (e.key is String && e.value is int) e.key as String: e.value as int,
      };
    }
    final g = j[SettingsKey.groupBy];
    if (g is String) groupBy = GroupBy.values.firstWhere((e) => e.name == g, orElse: () => GroupBy.group);
  }

  /// Nội dung file. [customServerUrl] null = máy chủ VanKey.
  String encode({String? customServerUrl}) => jsonEncode({
    SettingsKey.lockAfter: lockAfterSeconds,
    SettingsKey.theme: themeMode,
    SettingsKey.language: language,
    SettingsKey.accent: accent,
    SettingsKey.groupBy: groupBy.name,
    SettingsKey.sortBy: sortBy.name,
    SettingsKey.blockScreenshots: blockScreenshots,
    SettingsKey.showLogos: showLogos,
    SettingsKey.tagColors: tagColors,
    SettingsKey.extraTags: extraTags,
    SettingsKey.lastType: lastType.name,
    SettingsKey.snooze: {for (final e in snoozed.entries) e.key: e.value.toUtc().toIso8601String()},
    if (checks.isNotEmpty) SettingsKey.checks: {for (final e in checks.entries) e.key: e.value.toUtc().toIso8601String()},
    if (sync != null) SettingsKey.sync: sync,
    if (sessionRejected) SettingsKey.sessionRejected: true,
    // Rỗng = máy chủ VanKey. Luôn ghi để phân biệt với file cài đặt cũ chưa có khóa này.
    SettingsKey.serverUrl: customServerUrl ?? '',
  });
}
