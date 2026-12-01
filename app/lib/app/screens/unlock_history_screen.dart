import 'package:material_ui/material_ui.dart';

import '../../core/vault/unlock_log.dart';
import '../i18n.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/form_layout.dart';
import '../widgets/ui.dart';
import '../format.dart';

String _methodLabel(UnlockEvent e) {
  final method = switch (e.method) {
    UnlockMethod.password => tr('Mật khẩu'),
    UnlockMethod.recovery => tr('Mã khôi phục'),
    UnlockMethod.biometric => tr('Sinh trắc học'),
    UnlockMethod.recoveryReset => tr('Đặt lại bằng mã khôi phục'),
    UnlockMethod.remembered => tr('Tự mở (không khóa)'),
    UnlockMethod.signIn => tr('Đăng nhập trên thiết bị'),
    UnlockMethod.reauth => tr('Xác thực lại'),
    _ => e.method,
  };
  return e.ok ? method : tr('Nhập sai: {p0}', {'p0': method});
}

/// Lịch sử mở khóa của mọi thiết bị dùng chung kho, mới nhất trước.
class UnlockHistoryScreen extends StatefulWidget {
  const UnlockHistoryScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  State<UnlockHistoryScreen> createState() => _UnlockHistoryScreenState();
}

class _UnlockHistoryScreenState extends State<UnlockHistoryScreen> {
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final error = await widget.controller.refreshUnlockHistory();
    if (!mounted) return;
    setState(() {
      _error = error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller.historyChanges,
        builder: (context, _) {
          final controller = widget.controller;
          final events = controller.unlockEvents;
          final colors = AppColors.of(context);
          return Scaffold(
            appBar: AppBar(title: Text(tr('Lịch sử mở khóa'))),
            body: ListView(
              padding: formPadding(MediaQuery.sizeOf(context).width, const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl)),
              children: [
                Notice(
                  tr('Được mã hóa và lưu tách khỏi kho. Khi dùng máy chủ, lịch sử của mọi thiết bị được gom lại, giữ 500 dòng gần nhất. Mở trên bản web không được ghi. Người mở được kho hoặc can thiệp vào máy có thể làm sai lịch sử.'),
                  icon: Icons.info_outline,
                ),
                if (_loading) const Padding(padding: EdgeInsets.only(top: Gap.md), child: LinearProgressIndicator()),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: Gap.md), child: Notice(_error!, tone: NoticeTone.warn, icon: Icons.cloud_off_outlined)),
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
                          formatDateTime(e.at),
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
