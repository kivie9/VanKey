/// Máy chủ không còn chấp nhận phiên đăng nhập: thông báo và để người dùng chọn. App không tự xóa kho, tạo tài
/// khoản hay tải kho đi đâu.
library;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../screens/cloudflare_screens.dart';
import '../screens/forgot_password_screen.dart';
import '../theme.dart';
import '../vault_controller.dart';
import 'backup_export.dart';
import 'common.dart';
import 'reauth.dart';
import 'ui.dart';

enum _Choice { signIn, forgot, recreate, backup, localOnly }

bool _dialogOpen = false;

/// Dải nhắc ở đầu màn hình, bấm để mở lại hộp thoại lựa chọn. Không có gì để báo thì không chiếm chỗ.
class SessionRejectedBanner extends StatelessWidget {
  const SessionRejectedBanner({super.key, required this.controller, this.padding = const EdgeInsets.all(Gap.sm)});
  final VaultController controller;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller.syncChanges,
        builder: (context, _) {
          if (!controller.sessionRejected) return const SizedBox.shrink();
          return Padding(
            padding: padding,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showSessionRejectedDialog(context, controller),
              child: Semantics(
                button: true,
                child: Notice(
                  tr('Máy chủ từ chối phiên đăng nhập, kho đang không đồng bộ. Bấm để xem lựa chọn.'),
                  tone: NoticeTone.warn,
                  icon: Icons.cloud_off_outlined,
                ),
              ),
            ),
          );
        },
      );
}

/// Hộp thoại lựa chọn. Cố ý không có lựa chọn nào xóa kho.
Future<void> showSessionRejectedDialog(BuildContext context, VaultController controller) async {
  if (_dialogOpen || !controller.sessionRejected) return;
  _dialogOpen = true;
  final _Choice? choice;
  try {
    choice = await showDialog<_Choice>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.cloud_off_outlined),
        title: Text(tr('Máy chủ không còn chấp nhận phiên đăng nhập này')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Có thể phiên đã hết hạn, thiết bị đã bị gỡ hoặc tài khoản không còn. Kho trên máy này vẫn còn nguyên, nhưng đang không đồng bộ.')),
            const SizedBox(height: Gap.lg),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, _Choice.signIn),
              icon: const Icon(Icons.login),
              label: Text(tr('Đăng nhập lại')),
            ),
            const SizedBox(height: Gap.sm),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, _Choice.forgot),
              icon: const Icon(Icons.lock_reset),
              label: Text(tr('Quên mật khẩu')),
            ),
            const SizedBox(height: Gap.sm),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, _Choice.recreate),
              icon: const Icon(Icons.person_add_alt),
              label: Text(tr('Tạo lại tài khoản')),
            ),
            const SizedBox(height: Gap.sm),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, _Choice.backup),
              icon: const Icon(Icons.save_alt),
              label: Text(tr('Xuất bản sao lưu')),
            ),
            const SizedBox(height: Gap.sm),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, _Choice.localOnly),
              icon: const Icon(Icons.phone_android),
              label: Text(tr('Chỉ dùng trên máy này')),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Để sau')))],
      ),
    );
  } finally {
    _dialogOpen = false;
  }
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case _Choice.forgot:
      await pushPage(context, ForgotPasswordScreen(controller: controller));
    case _Choice.signIn || _Choice.recreate:
      await pushPage(
        context,
        CloudflareLoginScreen(
          controller: controller,
          initialUsername: controller.accountName,
          initialRegister: choice == _Choice.recreate,
        ),
      );
    case _Choice.backup:
      await _verifiedBackup(context, controller);
    case _Choice.localOnly:
      final messenger = ScaffoldMessenger.of(context);
      final ok = await confirmDialog(
        context,
        title: tr('Chỉ dùng trên máy này?'),
        message: tr('App sẽ bỏ phiên đăng nhập cũ và tắt đồng bộ. Kho trên máy này giữ nguyên, máy chủ không bị thay đổi. Sau này bạn vẫn bật đồng bộ lại được.'),
        confirmLabel: tr('Tắt đồng bộ'),
      );
      if (!ok) return;
      await controller.keepLocalOnly();
      messenger.showMessage(tr('Kho giờ chỉ dùng trên máy này'));
  }
}

Future<void> _verifiedBackup(BuildContext context, VaultController controller) async {
  if (!await ensureVerified(context, controller) || !context.mounted) return;
  await saveBackup(context, controller);
}

/// Đăng xuất khi máy chủ đã từ chối phiên: không đồng bộ được nữa và có thể không còn bản nào khác của kho.
Future<void> confirmRejectedSignOut(BuildContext context, VaultController controller) async {
  final danger = AppColors.of(context).danger;
  // `null` = hủy, `false` = xuất bản sao lưu (chưa đăng xuất), `true` = đăng xuất.
  final signOut = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: danger),
      title: Text(tr('Xóa kho trên máy này?')),
      scrollable: true,
      content: Text(tr('Máy chủ không còn chấp nhận phiên đăng nhập này và có thể không còn bản nào của kho. Đăng xuất sẽ xóa toàn bộ kho trên máy này, không chỉ những thay đổi chưa đồng bộ.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Hủy'))),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Xuất bản sao lưu'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('Vẫn đăng xuất')),
        ),
      ],
    ),
  );
  if (signOut == null || !context.mounted) return;
  if (!signOut) return _verifiedBackup(context, controller);
  await controller.signOutCloudflare(force: true);
}
