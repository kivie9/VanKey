import 'package:material_ui/material_ui.dart';

import '../widgets/forgot_help_link.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/auth_shell.dart';
import '../widgets/ui.dart';
import '../i18n.dart';

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _text = TextEditingController();
  bool _show = false;
  bool _recovery = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.biometricEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.controller.unlockWithBiometric());
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final c = widget.controller;
    if (_text.text.isEmpty || c.busy) return;
    final ok = _recovery ? await c.unlockWithRecovery(_text.text) : await c.unlockWithPassphrase(_text.text);
    if (ok) _text.clear();
  }

  Future<void> _switchAccount(BuildContext context) async {
    final rejected = widget.controller.sessionRejected;
    // Máy chủ đã từ chối phiên thì không hứa là còn bản ở đâu khác.
    final synced = !rejected && widget.controller.hasSyncedCopy;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Đổi tài khoản?')),
        content: Text(rejected
            ? tr('Máy chủ không còn chấp nhận phiên đăng nhập này và có thể không còn bản nào của kho. Đổi tài khoản sẽ xóa toàn bộ kho trên máy này. Nếu cần giữ dữ liệu, hãy hủy, mở khóa kho rồi xuất bản sao lưu.')
            : synced
            ? tr('Kho sẽ được gỡ khỏi máy này để đăng nhập tài khoản khác. Dữ liệu đã đồng bộ vẫn còn; thay đổi chưa kịp đồng bộ sẽ mất.')
            : tr('Kho này chỉ nằm trên máy, chưa đồng bộ tài khoản nào. Đổi tài khoản sẽ làm mất vĩnh viễn mọi dữ liệu trong kho.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Hủy'))),
          FilledButton(
            style: synced ? null : FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error, foregroundColor: Theme.of(ctx).colorScheme.onError),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Đổi tài khoản')),
          ),
        ],
      ),
    );
    if (ok == true) await widget.controller.switchAccount();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge([c.statusChanges, c.syncChanges]),
      builder: (context, _) => AuthShell(children: [
        Text(tr('Kho đang khóa'), style: text.headlineMedium),
        const SizedBox(height: Gap.xl),
        // Máy này chưa nhận mật khẩu mới: không nói thì người dùng gõ mật khẩu mới và chỉ thấy "sai mật khẩu".
        if (c.sessionRejected)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.lg),
            child: Notice(tr('Máy chủ đã từ chối phiên của máy này. Nếu bạn vừa đổi mật khẩu ở máy khác, hãy mở bằng mật khẩu cũ, rồi đăng nhập lại bằng mật khẩu mới.'), tone: NoticeTone.warn, icon: Icons.cloud_off_outlined),
          ),
        TextField(
          controller: _text,
          autofocus: true,
          obscureText: !_show && !_recovery,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: _recovery ? TextCapitalization.characters : TextCapitalization.none,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: _recovery ? tr('Mã khôi phục') : tr('Mật khẩu kho'),
            suffixIcon: _recovery
                ? null
                : IconButton(
                    tooltip: _show ? tr('Ẩn') : tr('Hiện'),
                    icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _show = !_show),
                  ),
          ),
        ),
        if (c.error != null) Padding(padding: const EdgeInsets.only(top: Gap.md), child: Notice(c.error!, tone: NoticeTone.error, icon: Icons.error_outline)),
        const SizedBox(height: Gap.xl),
        FilledButton(
          onPressed: c.busy ? null : _submit,
          child: c.busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(tr('Mở khóa')),
        ),
        if (c.bioNeedsReenable && !c.biometricEnabled)
          Padding(
            padding: const EdgeInsets.only(top: Gap.md),
            child: Notice(tr('Mở khóa bằng {p0} đã được nâng cấp để an toàn hơn. Sau khi mở bằng mật khẩu, bật lại trong Cài đặt > Tài khoản.', {'p0': VaultController.bioName}), tone: NoticeTone.info, icon: Icons.fingerprint),
          ),
        if (c.biometricEnabled) ...[
          const SizedBox(height: Gap.md),
          OutlinedButton.icon(onPressed: c.busy ? null : c.unlockWithBiometric, icon: const Icon(Icons.fingerprint), label: Text(tr('Mở bằng {p0}', {'p0': VaultController.bioName}))),
        ],
        const SizedBox(height: Gap.lg),
        TextButton(
          onPressed: c.busy
              ? null
              : () => setState(() {
                    _recovery = !_recovery;
                    _text.clear();
                    c.error = null;
                  }),
          child: Text(_recovery ? tr('Dùng mật khẩu') : tr('Quên mật khẩu? Dùng mã khôi phục')),
        ),
        // Người kẹt ở màn khóa cần hướng dẫn nhất, và không vào được Cài đặt.
        if (_recovery || c.sessionRejected) const ForgotHelpLink(),
        TextButton(
          onPressed: c.busy ? null : () => _switchAccount(context),
          child: Text(tr('Đổi tài khoản')),
        ),
      ]),
    );
  }
}
