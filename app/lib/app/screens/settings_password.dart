part of 'settings_tab.dart';

class _NewPasswordDialog extends StatefulWidget {
  const _NewPasswordDialog();

  @override
  State<_NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<_NewPasswordDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok =
        AccountPolicy.checkNewPassword(_a.text) == null && _a.text == _b.text;
    return _PasswordPage(
      title: tr('Đặt mật khẩu'),
      note: tr(
        'Từ giờ app sẽ hỏi mật khẩu này mỗi khi mở. Quên mật khẩu thì chỉ mở lại được bằng mã khôi phục.',
      ),
      confirmLabel: tr('Đặt'),
      onConfirm: ok ? () => Navigator.pop(context, _a.text) : null,
      children: [
        _pwField(
          _a,
          tr('Mật khẩu (từ {p0} ký tự)', {
            'p0': AccountPolicy.minPasswordLength,
          }),
          () => setState(() {}),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.lg),
          child: NewPasswordHint(_a.text),
        ),
        _pwField(_b, tr('Nhập lại'), () => setState(() {})),
      ],
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _cur = TextEditingController();
  final _a = TextEditingController();
  final _b = TextEditingController();

  @override
  void dispose() {
    _cur.dispose();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, String label) =>
      _pwField(c, label, () => setState(() {}));

  @override
  Widget build(BuildContext context) {
    final ok =
        _cur.text.isNotEmpty &&
        AccountPolicy.checkNewPassword(_a.text) == null &&
        _a.text == _b.text;
    return _PasswordPage(
      title: tr('Đổi mật khẩu kho'),
      confirmLabel: tr('Đổi'),
      onConfirm: ok ? () => Navigator.pop(context, (_cur.text, _a.text)) : null,
      children: [
        _field(_cur, tr('Mật khẩu hiện tại')),
        _field(
          _a,
          tr('Mật khẩu mới (từ {p0} ký tự)', {
            'p0': AccountPolicy.minPasswordLength,
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.lg),
          child: NewPasswordHint(_a.text),
        ),
        _field(_b, tr('Nhập lại mật khẩu mới')),
      ],
    );
  }
}

Widget _pwField(
  TextEditingController c,
  String label,
  VoidCallback onChanged,
) => Padding(
  padding: const EdgeInsets.only(bottom: Gap.lg),
  child: TextField(
    controller: c,
    obscureText: true,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: (_) => onChanged(),
    decoration: InputDecoration(labelText: label),
  ),
);

/// Trang riêng cho việc đặt/đổi mật khẩu: các ô nhập ở trên, nút xác nhận dính đáy.
class _PasswordPage extends StatelessWidget {
  const _PasswordPage({
    required this.title,
    required this.children,
    required this.confirmLabel,
    required this.onConfirm,
    this.note,
  });
  final String title;
  final String? note;
  final List<Widget> children;
  final String confirmLabel;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: formPadding(MediaQuery.sizeOf(context).width),
        children: [
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.xl),
              child: Text(note!, style: TextStyle(color: colors.muted)),
            ),
          ...children,
        ],
      ),
      bottomNavigationBar: FormBar(
        padding: const EdgeInsets.all(Gap.lg),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Hủy')),
              ),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: onConfirm,
                child: Text(confirmLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
