import 'dart:convert';

import '../core/sync/cloudflare_sync.dart' show CustomHeaders;
import 'constants.dart';
import 'secure_prefs.dart';

/// Máy chủ đồng bộ đã chọn: máy chủ VanKey, hoặc một máy chủ tự dựng cùng mã mời và header riêng của nó.
///
/// Địa chỉ được lưu trong file cài đặt (người gọi lo việc đó); mã mời và header có thể chứa token nên cất trong kho
/// khóa của hệ điều hành.
final class ServerConfig {
  ServerConfig({this._prefs = const SecurePrefs()});

  final SecurePrefs _prefs;

  static const inviteKey = 'server.invite';
  static const headersKey = 'server.headers';

  /// Địa chỉ máy chủ tự dựng; `null` = dùng máy chủ VanKey. Giữ nguyên khi đăng xuất hay xóa kho.
  String? customUrl;

  /// Mã mời của máy chủ tự dựng (chỉ gửi khi tạo tài khoản).
  String inviteCode = '';

  /// Tham số tùy chỉnh của máy chủ tự dựng, gửi dưới dạng HTTP header.
  Map<String, String> headers = const {};

  bool get isSelfHost => customUrl != null;
  String get url => customUrl ?? ServerPolicy.defaultUrl;

  /// Tên ngắn để hiện trên giao diện.
  String get name {
    final u = customUrl;
    if (u == null) return ServerPolicy.officialName;
    final parsed = Uri.parse(u);
    return parsed.hasPort ? '${parsed.host}:${parsed.port}' : parsed.host;
  }

  /// Header gửi kèm yêu cầu tới [baseUrl]: chỉ cho đúng máy chủ tự dựng đã cấu hình.
  Map<String, String> headersFor(String baseUrl) =>
      isSelfHost && customUrlFrom(baseUrl) == customUrl ? headers : const {};

  /// Chỉ cho phép HTTPS, trừ máy cục bộ (để thử). Chặn gửi đăng nhập qua mạng không mã hóa.
  static bool isAllowedUrl(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null || !u.hasAuthority || u.host.isEmpty) return false;
    if (u.scheme == ServerPolicy.secureScheme) return true;
    return u.scheme == ServerPolicy.devScheme && ServerPolicy.devHosts.contains(u.host);
  }

  /// Địa chỉ đã chuẩn hóa nếu [url] là một máy chủ tự dựng hợp lệ; `null` nếu là máy chủ VanKey hoặc không hợp lệ.
  static String? customUrlFrom(String url) {
    final u = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (!isAllowedUrl(u) || u == ServerPolicy.defaultUrl || u == ServerPolicy.backupUrl) return null;
    return u;
  }

  /// Đọc mã mời và header đã cất (chỉ khi đang dùng máy chủ tự dựng).
  Future<void> loadSecrets() async {
    if (!isSelfHost) return;
    inviteCode = await _prefs.read(inviteKey) ?? '';
    headers = await _readHeaders();
  }

  Future<Map<String, String>> _readHeaders() async {
    try {
      final raw = await _prefs.read(headersKey);
      if (raw == null) return const {};
      return Map.unmodifiable(Map<String, String>.from(jsonDecode(raw) as Map<String, dynamic>));
    } on Object {
      return const {};
    }
  }

  /// Chọn máy chủ. [selfHostUrl] null = máy chủ VanKey. Trả `false` (không đổi gì) nếu địa chỉ không hợp lệ.
  Future<bool> select({String? selfHostUrl, String inviteCode = '', Map<String, String> headers = const {}}) async {
    if (selfHostUrl != null && !isAllowedUrl(selfHostUrl)) return false;
    final url = selfHostUrl == null ? null : customUrlFrom(selfHostUrl);
    await _setInviteCode(url == null ? '' : inviteCode.trim());
    await _setHeaders(url == null ? const {} : headers);
    customUrl = url;
    return true;
  }

  /// Đăng nhập được máy chủ nào thì lần sau dùng máy chủ đó. Đổi máy chủ thì bỏ mã mời và header của máy chủ cũ.
  Future<void> remember(String base) async {
    final url = customUrlFrom(base);
    if (url == customUrl) return;
    await _setInviteCode('');
    await _setHeaders(const {});
    customUrl = url;
  }

  Future<void> _setHeaders(Map<String, String> value) async {
    headers = Map.unmodifiable({
      for (final e in value.entries)
        if (CustomHeaders.nameAllowed(e.key) && CustomHeaders.valueAllowed(e.value)) e.key: e.value,
    });
    await _prefs.write(headersKey, headers.isEmpty ? null : jsonEncode(headers));
  }

  Future<void> _setInviteCode(String code) async {
    inviteCode = code;
    await _prefs.write(inviteKey, code);
  }
}
