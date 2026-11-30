import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'vault_controller.dart';
import 'widgets/ui.dart';
import 'widgets/common.dart';

/// Nạp và xóa dữ liệu mẫu (trang Cài đặt và tab Công cụ).
Future<void> loadDemoData(
  BuildContext context,
  VaultController controller,
) async {
  final ok = await confirmDialog(
    context,
    title: tr('Nạp dữ liệu mẫu?'),
    message: tr(
      'Thêm khoảng 30 mục giả (đủ loại, logo, 2FA, nhắc nhở, thẻ) vào kho này để xem giao diện. Không nạp vào kho thật bạn đang dùng.',
    ),
    confirmLabel: tr('Nạp'),
  );
  if (!ok || !context.mounted) return;
  final n = controller.addDemoData();
  ScaffoldMessenger.of(context).showMessage(tr('Đã thêm {p0} mục mẫu', {'p0': n}));
}

Future<void> removeDemoData(
  BuildContext context,
  VaultController controller,
) async {
  final count = controller.demoItems.length;
  if (count == 0) {
    ScaffoldMessenger.of(context)
        .showMessage(tr('Không còn mục mẫu nào'));
    return;
  }
  final ok = await confirmDialog(
    context,
    title: tr('Xóa dữ liệu mẫu?'),
    message: tr(
      'Xóa hẳn {p0} mục mẫu (kể cả trên máy khác khi đồng bộ). Mục mẫu bạn đã sửa và mục của bạn được giữ nguyên.',
      {'p0': count},
    ),
    confirmLabel: tr('Xóa'),
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final n = controller.removeDemoData();
  ScaffoldMessenger.of(
    context,
  ).showMessage(tr('Đã xóa {p0} mục mẫu', {'p0': n}));
}

