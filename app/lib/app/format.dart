/// Định dạng ngày giờ hiển thị cho người dùng: mọi màn dùng chung, không tự ghép chuỗi riêng.
library;

import 'i18n.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Ngày giờ theo giờ máy, dạng `dd/MM/yyyy HH:mm:ss` (nhận cả giờ UTC lẫn giờ địa phương).
String formatDateTime(DateTime t) {
  final l = t.toLocal();
  return '${_two(l.day)}/${_two(l.month)}/${l.year} ${_two(l.hour)}:${_two(l.minute)}:${_two(l.second)}';
}

/// Ngày theo giờ máy, dạng `yyyy-MM-dd` (dạng lưu trong trường "Hết hạn").
String formatIsoDate(DateTime t) {
  final l = t.toLocal();
  return '${l.year}-${_two(l.month)}-${_two(l.day)}';
}

/// Khoảng thời gian đã trôi qua tính đến [now] (mặc định: bây giờ), ví dụ "5 phút trước".
String timeAgo(DateTime? t, {DateTime? now}) {
  if (t == null) return tr('chưa lần nào');
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inSeconds < 60) return tr('vừa xong');
  if (d.inMinutes < 60) return tr('{p0} phút trước', {'p0': d.inMinutes});
  if (d.inHours < 24) return tr('{p0} giờ trước', {'p0': d.inHours});
  return tr('{p0} ngày trước', {'p0': d.inDays});
}
