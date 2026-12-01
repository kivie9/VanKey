import 'package:url_launcher/url_launcher.dart';

import 'constants.dart';
import 'i18n.dart';

/// Các trang pháp lý công khai (Điều khoản, Quyền riêng tư, Xóa tài khoản, Bảo mật).
///
/// Mặc định là https://vankey.onigix.com (giống site/astro.config.mjs).
/// Đổi sang địa chỉ khác lúc build: `--dart-define=SITE_URL=https://...`.
/// Đặt SITE_URL rỗng thì các link ẩn đi.
abstract final class Legal {
  static const siteUrl = String.fromEnvironment('SITE_URL', defaultValue: 'https://vankey.onigix.com');

  /// Link tới [page] theo ngôn ngữ đang dùng, hoặc null nếu chưa đặt SITE_URL.
  static Uri? uri(LegalPage page) {
    if (siteUrl.isEmpty) return null;
    final path = Lang.current == LangCode.en ? page.enPath : page.viPath;
    return Uri.parse(siteUrl.replaceAll(RegExp(r'/+$'), '') + path);
  }

  static Future<void> open(LegalPage page) async {
    final link = uri(page);
    if (link == null) return;
    await launchUrl(link, mode: LaunchMode.externalApplication);
  }
}

/// Các trang pháp lý. Đường dẫn khớp với site/src/pages.
enum LegalPage {
  terms('/dieu-khoan/', '/en/terms/'),
  privacy('/quyen-rieng-tu/', '/en/privacy/'),
  delete('/xoa-tai-khoan/', '/en/delete-account/'),
  security('/bao-mat/', '/en/security/'),
  forgotPassword('/quen-mat-khau/', '/en/forgot-password/');

  const LegalPage(this.viPath, this.enPath);
  final String viPath;
  final String enPath;
}
