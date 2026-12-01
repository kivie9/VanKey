/// Các dải nhắc về tài khoản ở đầu màn hình. Không có gì để báo thì không chiếm chỗ.
library;

import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../format.dart';
import '../i18n.dart';
import '../screens/forgot_password_screen.dart';
import '../theme.dart';
import '../vault_controller.dart';
import 'common.dart';
import 'reauth.dart';
import 'recovery_actions.dart';
import 'secret_field.dart';
import 'session_rejected.dart';
import 'ui.dart';

class AccountBanners extends StatelessWidget {
  const AccountBanners({super.key, required this.controller, this.padding = const EdgeInsets.all(Gap.sm)});
  final VaultController controller;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SessionRejectedBanner(controller: controller, padding: padding),
          _ServerKeysBanner(controller: controller, padding: padding),
          _ResetPendingBanner(controller: controller, padding: padding),
          _CheckReminder(controller: controller, padding: padding),
        ],
      );
}

/// Dải nhắc bấm được.
class TapNotice extends StatelessWidget {
  const TapNotice(this.text, {super.key, required this.onTap, required this.padding, this.icon = Icons.info_outline, this.tone = NoticeTone.warn});
  final String text;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final IconData icon;
  final NoticeTone tone;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Semantics(button: true, child: Notice(text, tone: tone, icon: icon)),
        ),
      );
}

class _ServerKeysBanner extends StatelessWidget {
  const _ServerKeysBanner({required this.controller, required this.padding});
  final VaultController controller;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller.syncChanges,
        builder: (context, _) => !controller.serverKeysUntrusted
            ? const SizedBox.shrink()
            : TapNotice(
                tr('Dữ liệu khóa trên máy chủ không xác thực được. Kho trên máy này vẫn an toàn. Bấm để xem cách sửa.'),
                padding: padding,
                tone: NoticeTone.error,
                icon: Icons.gpp_maybe_outlined,
                onTap: () => _repairServerKeys(context, controller),
              ),
      );
}

Future<void> _repairServerKeys(BuildContext context, VaultController controller) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await confirmDialog(
    context,
    title: tr('Sửa dữ liệu khóa trên máy chủ?'),
    message: tr('Nếu bạn vừa đổi mật khẩu hoặc mã khôi phục trên một máy dùng bản VanKey cũ, hãy hủy và cập nhật máy đó. Sửa từ đây sẽ làm mật khẩu và mã khôi phục của máy này có hiệu lực cho mọi thiết bị.'),
    confirmLabel: tr('Sửa từ máy này'),
  );
  if (!ok || !context.mounted) return;
  if (!await ensureVerified(context, controller, always: true)) return;
  final error = await controller.repairServerKeys();
  messenger.showMessage(error ?? tr('Đã sửa dữ liệu khóa trên máy chủ'));
}

/// Đang có yêu cầu đặt lại mật khẩu: mọi thiết bị đang đồng bộ đều thấy, để chủ tài khoản kịp hủy.
class _ResetPendingBanner extends StatelessWidget {
  const _ResetPendingBanner({required this.controller, required this.padding});
  final VaultController controller;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller.syncChanges,
        builder: (context, _) {
          final pending = controller.resetPending;
          if (pending == null) return const SizedBox.shrink();
          final String text;
          if (!pending.own) {
            text = tr('Thiết bị "{p0}" đã yêu cầu đặt lại mật khẩu, hiệu lực từ {p1}. Không phải bạn? Bấm để hủy.', {'p0': pending.deviceName, 'p1': formatDateTime(pending.readyAt)});
          } else if (pending.readyBy(DateTime.now())) {
            text = tr('Đã đặt được mật khẩu mới. Bấm để tiếp tục.');
          } else {
            text = tr('Đang chờ đặt lại mật khẩu, đặt được từ {p0}.', {'p0': formatDateTime(pending.readyAt)});
          }
          return TapNotice(
            text,
            padding: padding,
            tone: pending.own ? NoticeTone.info : NoticeTone.error,
            icon: Icons.lock_reset,
            onTap: () => pushPage(context, ForgotPasswordScreen(controller: controller)),
          );
        },
      );
}

/// Lời nhắc phòng quên: thỉnh thoảng kiểm tra còn nhớ mật khẩu và còn giữ recovery key. Không chặn việc dùng app.
class _CheckReminder extends StatelessWidget {
  const _CheckReminder({required this.controller, required this.padding});
  final VaultController controller;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([controller.prefsChanges, controller.statusChanges]),
        builder: (context, _) {
          final due = controller.dueCheck;
          if (due == null) return const SizedBox.shrink();
          return TapNotice(
            due == PreventionPolicy.password
                ? tr('Lâu rồi bạn chưa nhập mật khẩu. Bấm để kiểm tra còn nhớ không.')
                : tr('Bạn còn giữ recovery key không? Bấm để kiểm tra.'),
            padding: padding,
            tone: NoticeTone.info,
            icon: Icons.psychology_alt_outlined,
            onTap: () => showCheckDialog(context, controller, due),
          );
        },
      );
}

enum _CheckChoice { later, check, help }

Future<void> showCheckDialog(BuildContext context, VaultController controller, String what) async {
  final password = what == PreventionPolicy.password;
  final input = TextEditingController();
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showDialog<_CheckChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(password ? tr('Bạn còn nhớ mật khẩu kho?') : tr('Bạn còn giữ recovery key?')),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: password
            ? SecretField(controller: input, autofocus: true, decoration: InputDecoration(labelText: tr('Mật khẩu kho')))
            : TextField(controller: input, autofocus: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: tr('Mã khôi phục'))),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, _CheckChoice.later), child: Text(tr('Để sau'))),
        TextButton(onPressed: () => Navigator.pop(ctx, _CheckChoice.help), child: Text(password ? tr('Tôi quên mật khẩu') : tr('Tạo mã mới'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, _CheckChoice.check), child: Text(tr('Kiểm tra'))),
      ],
    ),
  );
  // Không dispose ngay: hộp thoại còn đang chạy hiệu ứng đóng và vẫn dùng ô này.
  switch (choice) {
    case _CheckChoice.later:
      await controller.snoozeCheck(what);
    case _CheckChoice.help:
      if (!context.mounted) return;
      password ? await pushPage(context, ForgotPasswordScreen(controller: controller)) : await createRecoveryKeyFlow(context, controller);
    case _CheckChoice.check:
      if (input.text.isEmpty) return;
      final error = await controller.checkSecret(what, input.text);
      messenger.showMessage(error ?? (password ? tr('Đúng mật khẩu') : tr('Recovery key vẫn dùng được')));
    case null:
      break;
  }
}
