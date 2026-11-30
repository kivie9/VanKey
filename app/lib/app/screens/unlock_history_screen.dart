import 'package:material_ui/material_ui.dart';

import '../../core/vault/unlock_log.dart';
import '../i18n.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/form_layout.dart';
import '../widgets/ui.dart';

String _methodLabel(UnlockEvent e) {
  final method = switch (e.method) {
    UnlockMethod.password => tr('Mật khẩu'),
    UnlockMethod.recovery => tr('Mã khôi phục'),
    UnlockMethod.biometric => tr('Sinh trắc học'),
    UnlockMethod.remembered => tr('Tự mở (không khóa)'),
    UnlockMethod.signIn => tr('Đăng nhập trên thiết bị'),
    UnlockMethod.reauth => tr('Xác thực lại'),
    _ => e.method,
  };
  return e.ok ? method : tr('Nhập sai: {p0}', {'p0': method});
}

String _time(DateTime utc) {
  final t = utc.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// Lịch sử mở khóa của mọi thiết bị dùng chung kho, mới nhất trước.
class UnlockHistoryScreen extends StatelessWidget {
  const UnlockHistoryScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final events = UnlockLog.read(controller.data);
          final colors = AppColors.of(context);
          return Scaffold(
            appBar: AppBar(title: Text(tr('Lịch sử mở khóa'))),
            body: ListView(
              padding: formPadding(MediaQuery.sizeOf(context).width, const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl)),
              children: [
                Notice(
                  tr('Được mã hóa và đồng bộ cùng kho, giữ 50 dòng gần nhất cho mỗi thiết bị. Bản web không ghi. Người mở được kho hoặc can thiệp vào máy có thể làm sai lịch sử.'),
                  icon: Icons.info_outline,
                ),
                const SizedBox(height: Gap.lg),
                if (events.isEmpty)
                  Text(tr('Chưa có lần mở khóa nào được ghi.'))
                else
                  CardList(children: [
                    for (final e in events)
                      ListTile(
                        leading: IconBadge(e.ok ? Icons.lock_open_outlined : Icons.warning_amber_rounded, color: e.ok ? null : colors.warn),
                        title: Text(_methodLabel(e)),
                        subtitle: Text([
                          _time(e.at),
                          e.deviceId == controller.deviceId ? tr('{p0} (máy này)', {'p0': e.deviceName}) : e.deviceName,
                        ].join(' · ')),
                      ),
                  ]),
              ],
            ),
          );
        },
      );
}
