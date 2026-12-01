import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import 'common.dart';

/// Hiện một recovery key kèm nút chép.
class RecoveryKeyBox extends StatelessWidget {
  const RecoveryKeyBox(this.recoveryKey, {super.key});
  final String recoveryKey;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.xl),
          decoration: BoxDecoration(color: colors.field, borderRadius: BorderRadius.circular(Radii.lg)),
          child: SelectableText(
            recoveryKey,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(fontFamily: Fonts.mono, letterSpacing: 1, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: Gap.sm),
        OutlinedButton.icon(
          onPressed: () => copyText(context, recoveryKey, what: tr('Đã chép mã khôi phục (tự xóa clipboard sau 30 giây)')),
          icon: const Icon(Icons.copy_rounded),
          label: Text(tr('Chép mã')),
        ),
      ],
    );
  }
}

/// Hộp thoại bắt người dùng lưu mã **trước khi** mã có hiệu lực. `true` = đã lưu, làm tiếp; hủy thì không đổi gì.
Future<bool> confirmKeySavedDialog(BuildContext context, String recoveryKey) async {
  var saved = false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(tr('Lưu mã khôi phục mới')),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Mã mới chỉ hiện một lần và chưa có hiệu lực. Chép và cất ở nơi an toàn, ngoài thiết bị này.')),
              const SizedBox(height: Gap.md),
              RecoveryKeyBox(recoveryKey),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: saved,
                onChanged: (v) => setState(() => saved = v ?? false),
                title: Text(tr('Tôi đã lưu mã khôi phục ở nơi an toàn')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Hủy'))),
          FilledButton(onPressed: saved ? () => Navigator.pop(ctx, true) : null, child: Text(tr('Tiếp tục'))),
        ],
      ),
    ),
  );
  return ok == true;
}
