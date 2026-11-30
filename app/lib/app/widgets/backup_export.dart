import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../i18n.dart';
import '../vault_controller.dart';
import 'common.dart';

/// Hỏi chỗ lưu rồi ghi một file xuất ra, báo kết quả bằng thanh thông báo.
Future<void> saveExportFile(BuildContext context, VaultController controller, String name, Uint8List bytes, String mime) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final uri = await controller.external(
      () => FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime),
    );
    messenger.showMessage(uri == null ? tr('Đã hủy') : tr('Đã lưu {p0}', {'p0': name}));
  } on Object catch (e) {
    messenger.showMessage(tr('Không lưu được: {p0}', {'p0': e}));
  }
}

/// Lưu bản sao lưu mã hóa (.vkv). Người gọi lo việc xác thực lại.
Future<void> saveBackup(BuildContext context, VaultController controller) async {
  final bytes = await controller.backupBytes();
  if (context.mounted) {
    await saveExportFile(context, controller, Storage.backupFileName, bytes, Storage.backupMime);
  }
}
