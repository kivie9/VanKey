/// Các hộp thoại dùng chung của phần mã khôi phục: hỏi mật khẩu, tạo mã mới.
library;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import '../constants.dart';
import '../vault_controller.dart';
import 'common.dart';
import 'reauth.dart';
import 'recovery_key_box.dart';
import 'secret_field.dart';

/// Hỏi một hoặc hai ô bí mật. Trả `null` nếu hủy hoặc để trống ô nào.
Future<List<String>?> askSecrets(BuildContext context, {required String title, required List<String> labels, String? hint, String? confirmLabel}) async {
  final fields = [for (final _ in labels) TextEditingController()];
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint != null) Padding(padding: const EdgeInsets.only(bottom: Gap.md), child: Text(hint)),
            for (var i = 0; i < labels.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.sm),
                child: SecretField(controller: fields[i], autofocus: i == 0, decoration: InputDecoration(labelText: labels[i])),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Hủy'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(confirmLabel ?? tr('Tiếp tục'))),
      ],
    ),
  );
  // Không dispose ngay: hộp thoại còn đang chạy hiệu ứng đóng và vẫn dùng các ô này.
  final values = [for (final f in fields) f.text];
  return ok == true && values.every((v) => v.isNotEmpty) ? values : null;
}

enum _NewKey { keep, plain }

/// Tạo mã khôi phục mới. Khôi phục tài khoản đang bật thì người dùng chọn: giữ nó (cần mật khẩu và mạng), hoặc tạo mã
/// mới và để máy chủ tắt nó (không cần mật khẩu: đường cứu dữ liệu khi đã quên mật khẩu).
Future<void> createRecoveryKeyFlow(BuildContext context, VaultController controller) async {
  final messenger = ScaffoldMessenger.of(context);
  bool? enabled = false;
  if (controller.signedInToServer && !controller.sessionRejected) {
    // Không biết (mất mạng) thì vẫn cho tạo mã, kèm lời cảnh báo.
    enabled = await controller.accountRecoveryStatus().then((r) => r.enabled).timeout(Timing.recoveryProbe, onTimeout: () => null);
    if (!context.mounted) return;
  }

  final choice = await showDialog<_NewKey>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Tạo mã khôi phục mới?')),
      scrollable: true,
      content: Text([
        tr('Mã cũ (nếu có) sẽ không dùng được nữa. Mã mới chỉ hiện một lần.'),
        if (enabled == true) tr('Tài khoản đang bật khôi phục bằng recovery key. Giữ tính năng này cần mật khẩu hiện tại và mạng. Nếu quên mật khẩu, chọn tạo mã và tắt khôi phục.'),
        if (enabled == null) tr('Không kiểm tra được máy chủ. Nếu khôi phục tài khoản đang bật, tạo mã bây giờ sẽ tắt nó cho tới khi bạn bật lại.'),
      ].join('\n\n')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Hủy'))),
        if (enabled == true) ...[
          TextButton(onPressed: () => Navigator.pop(ctx, _NewKey.plain), child: Text(tr('Tạo mã và tắt khôi phục'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, _NewKey.keep), child: Text(tr('Giữ khôi phục'))),
        ] else
          FilledButton(onPressed: () => Navigator.pop(ctx, _NewKey.plain), child: Text(tr('Tạo'))),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;

  if (choice == _NewKey.keep) {
    await rotateRecoveryKey(context, controller);
    return;
  }

  // Mã khôi phục mở được cả kho: luôn hỏi lại.
  if (!await ensureVerified(context, controller, always: true) || !context.mounted) return;
  final key = await controller.newRecoveryKey();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Mã khôi phục')),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Cất ở nơi an toàn, ngoài thiết bị này. Cần mã này để mở lại kho khi quên mật khẩu hoặc mất máy.')),
          const SizedBox(height: Gap.md),
          SelectableText(key, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFamily: Fonts.mono)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => copyText(ctx, key, what: tr('Đã chép mã khôi phục')), child: Text(tr('Chép'))),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Tôi đã lưu'))),
      ],
    ),
  );
  if (enabled == true) messenger.showMessage(tr('Khôi phục bằng recovery key đã tắt. Bật lại trong Cài đặt khi có mật khẩu.'));
}

/// Tạo mã mới và bật (hoặc giữ) khôi phục tài khoản. Mã chỉ có hiệu lực sau khi người dùng xác nhận đã lưu.
Future<void> rotateRecoveryKey(BuildContext context, VaultController controller) async {
  final messenger = ScaffoldMessenger.of(context);
  final secrets = await askSecrets(context, title: tr('Nhập mật khẩu kho'), labels: [tr('Mật khẩu kho')]);
  if (secrets == null) return;
  final prepared = await controller.prepareRecoveryRotation(secrets.single);
  final rotation = prepared.rotation;
  if (rotation == null) {
    messenger.showMessage(prepared.error!);
    return;
  }
  if (!context.mounted) return;
  if (!await confirmKeySavedDialog(context, rotation.recoveryKey)) return;
  final error = await controller.commitRecoveryRotation(rotation);
  messenger.showMessage(error ?? tr('Đã đổi mã khôi phục'));
}
