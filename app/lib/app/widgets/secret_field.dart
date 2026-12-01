import 'package:material_ui/material_ui.dart';

import '../i18n.dart';

/// Ô nhập một bí mật (mật khẩu, mã khôi phục, mã mời): che sẵn, có nút mắt để xem lại mình đã nhập gì.
/// Mọi ô che chữ dùng widget này, để không chỗ nào thiếu nút mắt.
class SecretField extends StatefulWidget {
  const SecretField({super.key, required this.controller, required this.decoration, this.autofocus = false, this.onChanged, this.onSubmitted});

  final TextEditingController controller;

  /// Nhãn, lời giúp, lỗi. `suffixIcon` do widget này đặt.
  final InputDecoration decoration;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<SecretField> createState() => _SecretFieldState();
}

class _SecretFieldState extends State<SecretField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: !_show,
        autofocus: widget.autofocus,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        decoration: widget.decoration.copyWith(
          suffixIcon: IconButton(
            tooltip: _show ? tr('Ẩn') : tr('Hiện'),
            icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
      );
}
