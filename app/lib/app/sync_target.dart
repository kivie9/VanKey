/// Nơi đồng bộ đã chọn, lưu trong settings.json dưới khóa [SettingsKey.sync].
///
/// Mọi chỗ đọc/ghi cấu hình đồng bộ đi qua đây thay vì tự tra map bằng chuỗi. Định dạng JSON giữ nguyên như cũ,
/// kể cả khóa `email` của bản cũ (nay là `username`).
library;

sealed class SyncTarget {
  const SyncTarget();

  static const _type = 'type';

  /// `null` nếu chưa bật đồng bộ hoặc dữ liệu không hợp lệ.
  static SyncTarget? fromJson(Map<String, dynamic>? j) => switch (j?[_type]) {
        FolderTarget.kind when j!['path'] is String => FolderTarget(j['path'] as String),
        ServerTarget.kind => ServerTarget(
            url: j!['url'] is String ? j['url'] as String : null,
            username: '${j['username'] ?? j['email'] ?? ''}',
          ),
        DriveTarget.kind => DriveTarget('${j!['account'] ?? ''}'),
        _ => null,
      };

  Map<String, dynamic> toJson();
}

/// Một thư mục trên máy (ví dụ thư mục do Dropbox/OneDrive đồng bộ).
final class FolderTarget extends SyncTarget {
  const FolderTarget(this.path);
  static const kind = 'folder';
  final String path;

  @override
  Map<String, dynamic> toJson() => {SyncTarget._type: kind, 'path': path};
}

/// Máy chủ VanKey hoặc máy chủ tự dựng.
final class ServerTarget extends SyncTarget {
  const ServerTarget({this.url, required this.username});
  static const kind = 'cloudflare';

  /// Địa chỉ máy chủ lúc đăng nhập. Bản cũ chưa lưu lựa chọn máy chủ riêng nên vẫn cần đọc lại.
  final String? url;
  final String username;

  @override
  Map<String, dynamic> toJson() => {SyncTarget._type: kind, if (url != null) 'url': url, 'username': username};
}

/// Google Drive (thư mục ẩn của app).
final class DriveTarget extends SyncTarget {
  const DriveTarget(this.account);
  static const kind = 'drive';
  final String account;

  @override
  Map<String, dynamic> toJson() => {SyncTarget._type: kind, 'account': account};
}
