import 'dart:io';

/// Xóa thư mục tạm của test. App có thể còn đang ghi nốt file ngay khi test vừa xong, và Windows không cho xóa file
/// đang mở, nên thử lại trong khoảng 5 giây. File bị giữ mở mãi thì vẫn báo lỗi.
Future<void> deleteTempDir(Directory dir) async {
  for (var attempt = 1;; attempt++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (attempt >= 50) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
