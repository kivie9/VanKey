import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../legal.dart';
import '../theme.dart';

/// Một lựa chọn gọn trong form: ô chọn thẳng hàng với dòng chữ đầu tiên, bấm vào đâu trên hàng cũng đổi được.
class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.value, required this.onChanged, required this.title, this.note, this.semanticLabel});

  final bool value;

  /// `null` = đang khóa.
  final ValueChanged<bool>? onChanged;
  final Widget title;

  /// Dòng giải thích nhỏ bên dưới.
  final String? note;
  final String? semanticLabel;

  static const _boxSize = 24.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final change = onChanged;
    return InkWell(
      onTap: change == null ? null : () => change(!value),
      borderRadius: BorderRadius.circular(Radii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(
              dimension: _boxSize,
              child: Checkbox(
                value: value,
                semanticLabel: semanticLabel,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: change == null ? null : (v) => change(v ?? false),
              ),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DefaultTextStyle.merge(style: text.bodyMedium, child: title),
                    if (note != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(note!, style: text.bodySmall?.copyWith(color: AppColors.of(context).muted)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ô đồng ý Điều khoản và Chính sách quyền riêng tư, hiện trước nút đăng ký tài khoản máy chủ. Hai liên kết nằm ngay
/// trong câu. Nút đăng ký chỉ bật khi ô này được chọn; máy chủ cũng từ chối nếu thiếu phiên bản điều khoản.
class TermsConsent extends StatefulWidget {
  const TermsConsent({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  State<TermsConsent> createState() => _TermsConsentState();
}

class _TermsConsentState extends State<TermsConsent> {
  final _terms = TapGestureRecognizer()..onTap = () => Legal.open(LegalPage.terms);
  final _privacy = TapGestureRecognizer()..onTap = () => Legal.open(LegalPage.privacy);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Không có trang để mở (SITE_URL rỗng) thì tên văn bản là chữ thường.
    final linked = Legal.siteUrl.isNotEmpty;
    final accent = AppColors.of(context).accent;
    // Dấu cách không ngắt dòng: tên mỗi văn bản không bị chẻ đôi giữa hai dòng.
    String whole(String label) => label.replaceAll(' ', ' ');
    TextSpan link(String label, GestureRecognizer recognizer) => linked
        ? TextSpan(text: whole(label), recognizer: recognizer, style: TextStyle(color: accent, fontWeight: FontWeight.w600, decoration: TextDecoration.underline, decorationColor: accent))
        : TextSpan(text: whole(label));
    final names = {
      '{p0}': link(tr('Điều khoản sử dụng'), _terms),
      '{p1}': link(tr('Chính sách quyền riêng tư'), _privacy),
    };
    // Dịch cả câu rồi mới chèn liên kết, để mỗi ngôn ngữ tự đặt trật tự từ.
    final template = tr('Tôi đã đọc và đồng ý {p0} và {p1}');
    final spans = <InlineSpan>[];
    template.splitMapJoin(
      RegExp(r'\{p[01]\}'),
      onMatch: (m) {
        spans.add(names[m[0]]!);
        return '';
      },
      onNonMatch: (s) {
        if (s.isNotEmpty) spans.add(TextSpan(text: s));
        return '';
      },
    );
    return CheckRow(
      value: widget.value,
      onChanged: widget.onChanged,
      semanticLabel: tr('Tôi đã đọc và đồng ý {p0} và {p1}', {'p0': tr('Điều khoản sử dụng'), 'p1': tr('Chính sách quyền riêng tư')}),
      title: Text.rich(TextSpan(children: spans)),
    );
  }
}
