import 'package:material_ui/material_ui.dart';

import '../vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/reauth.dart';
import '../widgets/ui.dart';
import '../widgets/form_layout.dart';
import '../i18n.dart';

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([controller.vaultChanges, controller.prefsChanges]),
        builder: (context, _) {
          final items = controller.data.items.where((i) => i.inTrash).toList();
          return Scaffold(
            appBar: AppBar(
              title: Text(tr('Thùng rác')),
              actions: [
                if (items.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      final ok = await confirmDialog(
                        context,
                        title: tr('Dọn sạch thùng rác?'),
                        message: tr('{p0} mục sẽ bị xóa vĩnh viễn, không thể hoàn tác.', {'p0': items.length}),
                        confirmLabel: tr('Xóa hết'),
                        danger: true,
                      );
                      if (!ok || !context.mounted) return;
                      if (await ensureVerified(context, controller)) controller.emptyTrash();
                    },
                    child: Text(tr('Dọn sạch')),
                  ),
              ],
            ),
            body: items.isEmpty
                ? EmptyState(icon: Icons.delete_outline_rounded, title: tr('Thùng rác trống'), message: tr('Mục đã xóa nằm ở đây 30 ngày rồi tự xóa hẳn.'))
                : ListView(padding: formPadding(MediaQuery.sizeOf(context).width, const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl)), children: [
                    CardList(children: [
                    for (final i in items)
                      ListTile(
                        leading: Avatar.forItem(i),
                        title: Text(i.title),
                        subtitle: Text(i.subtitle),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(tooltip: tr('Khôi phục'), icon: const Icon(Icons.restore), onPressed: () => controller.restore(i)),
                          IconButton(
                            tooltip: tr('Xóa vĩnh viễn'),
                            icon: const Icon(Icons.delete_forever_outlined),
                            onPressed: () async {
                              final ok = await confirmDialog(
                                context,
                                title: tr('Xóa vĩnh viễn "{p0}"?', {'p0': i.title}),
                                message: tr('Không thể hoàn tác.'),
                                confirmLabel: tr('Xóa'),
                                danger: true,
                              );
                              if (!ok || !context.mounted) return;
                              if (await ensureVerified(context, controller)) controller.purge(i);
                            },
                          ),
                        ]),
                      ),
                    ]),
                  ]),
          );
        },
      );
}
