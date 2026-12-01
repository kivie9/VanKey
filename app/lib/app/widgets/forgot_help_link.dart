import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../legal.dart';

/// Mở trang hướng dẫn khi quên mật khẩu trên web, theo ngôn ngữ đang dùng. Bản build không đặt SITE_URL thì ẩn.
class ForgotHelpLink extends StatelessWidget {
  const ForgotHelpLink({super.key});

  @override
  Widget build(BuildContext context) => Legal.uri(LegalPage.forgotPassword) == null
      ? const SizedBox.shrink()
      : TextButton.icon(
          onPressed: () => Legal.open(LegalPage.forgotPassword),
          icon: const Icon(Icons.help_outline, size: 18),
          label: Text(tr('Xem hướng dẫn khi quên mật khẩu'), textAlign: TextAlign.center),
        );
}
