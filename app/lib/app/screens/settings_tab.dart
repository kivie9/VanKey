import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_icons/simple_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/import_export/exporters.dart';
import '../constants.dart';
import '../i18n.dart';
import '../legal.dart';
import '../widgets/common.dart';
import '../theme.dart';
import '../update_check.dart';
import '../widgets/form_layout.dart';
import '../widgets/reauth.dart';
import 'unlock_history_screen.dart';
import '../widgets/ui.dart';
import '../vault_controller.dart';
import 'cloudflare_screens.dart';
import 'duplicates_screen.dart';
import 'generator_screen.dart';
import 'health_screen.dart';
import 'import_screen.dart';
import 'info_screens.dart';
import 'qr_show_screen.dart';
import 'reminders_screen.dart';
import 'server_screen.dart';
import 'sync_screen.dart';
import 'theme_screen.dart';
import 'trash_screen.dart';

Future<void> loadDemoData(
  BuildContext context,
  VaultController controller,
) async {
  final ok = await confirmDialog(
    context,
    title: tr('Nạp dữ liệu mẫu?'),
    message: tr(
      'Thêm khoảng 30 mục giả (đủ loại, logo, 2FA, nhắc nhở, thẻ) vào kho này để xem giao diện. Không nạp vào kho thật bạn đang dùng.',
    ),
    confirmLabel: tr('Nạp'),
  );
  if (!ok || !context.mounted) return;
  final n = controller.addDemoData();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(tr('Đã thêm {p0} mục mẫu', {'p0': n}))),
  );
}

Future<void> removeDemoData(
  BuildContext context,
  VaultController controller,
) async {
  final count = controller.demoItems.length;
  if (count == 0) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Không còn mục mẫu nào'))));
    return;
  }
  final ok = await confirmDialog(
    context,
    title: tr('Xóa dữ liệu mẫu?'),
    message: tr(
      'Xóa hẳn {p0} mục mẫu (kể cả trên máy khác khi đồng bộ). Mục mẫu bạn đã sửa và mục của bạn được giữ nguyên.',
      {'p0': count},
    ),
    confirmLabel: tr('Xóa'),
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final n = controller.removeDemoData();
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(tr('Đã xóa {p0} mục mẫu', {'p0': n}))));
}

/// Nút bánh răng (góc trên trái) mở trang Cài đặt.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, required this.controller});
  final VaultController controller;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Cài đặt'),
    icon: const Icon(Icons.settings_outlined),
    onPressed: () => Navigator.of(context).push(
      PageRouteBuilder<void>(
        // Trượt từ trái sang (bánh răng nằm ở góc trái); thoát thì trượt về bên trái.
        transitionDuration: Timing.pageIn,
        reverseTransitionDuration: Timing.pageOut,
        pageBuilder: (_, _, _) => SettingsScreen(controller: controller),
        transitionsBuilder: (_, anim, _, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(-1, 0), end: Offset.zero)
              .animate(
                CurvedAnimation(
                  parent: anim,
                  curve: Curves.easeOutCubic,
                  reverseCurve: Curves.easeInCubic,
                ),
              ),
          child: child,
        ),
      ),
    ),
  );
}

/// Trang Cài đặt (mở từ bánh răng).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Cài đặt'))),
    body: SettingsTab(controller: controller),
  );
}

/// Một trang cài đặt: tiêu đề và danh sách mục bên trong.
class _Section {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> Function(BuildContext) children;
}

/// Một dòng menu. Mục có [section] mở danh sách cài đặt; mục có [page] mở một màn riêng; mục có [action] chạy ngay.
class _Entry {
  const _Entry(this.icon, this.title, this.subtitle, {this.section, this.page, this.action, this.danger = false});

  /// Tô màu cảnh báo cho nổi bật (Đăng xuất).
  final bool danger;
  final Future<void> Function(BuildContext)? action;
  final IconData icon;
  final String title;
  final String subtitle;
  final Future<_Section?> Function()? section;
  final Widget Function()? page;
}

/// Mở một trang cài đặt như trước (điện thoại): màn mới có nút quay lại.
void _openSection(
  BuildContext context,
  VaultController controller,
  _Section s,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ListenableBuilder(
        listenable: controller,
        builder: (ctx, _) => Scaffold(
          appBar: AppBar(title: Text(s.title)),
          body: ListView(
            padding: formPadding(MediaQuery.sizeOf(context).width),
            children: [CardList(children: s.children(ctx))],
          ),
        ),
      ),
    ),
  );
}

/// Bố cục menu cài đặt. Màn rộng (Windows): menu bên trái, nội dung mục đang chọn bên phải.
/// Màn hẹp: danh sách menu, mỗi mục mở một trang riêng.
class _SettingsBody extends StatefulWidget {
  const _SettingsBody({required this.controller, required this.entries, required this.links});

  /// Link ra ngoài: hàng nút tròn nhỏ dưới menu.
  final List<(IconData, String, Uri)> links;
  final VaultController controller;
  final List<_Entry> entries;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  static const _wideBreakpoint = 760.0;
  static const _navWidth = 280.0;

  int _sel = 0;
  Future<_Section?>? _future;

  void _select(int i) {
    setState(() {
      _sel = i;
      _future = widget.entries[i].section?.call();
    });
  }

  Future<void> _tap(BuildContext context, int i, bool wide) async {
    final e = widget.entries[i];
    if (e.action != null) {
      await e.action!(context);
      return;
    }
    if (e.page != null) {
      unawaited(pushPage(context, e.page!()));
      return;
    }
    if (wide) {
      _select(i);
      return;
    }
    final s = await e.section!();
    if (!context.mounted || s == null) return;
    _openSection(context, widget.controller, s);
  }

  Widget _linkRow() => Padding(
    padding: const EdgeInsets.only(top: Gap.lg),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final (icon, label, url) in widget.links)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
            child: IconButton.filledTonal(
              tooltip: label,
              iconSize: 20,
              icon: Icon(icon),
              onPressed: () => launchUrl(url, mode: LaunchMode.externalApplication),
            ),
          ),
      ],
    ),
  );

  Widget _pane(BuildContext context) {
    if (widget.entries[_sel].section == null) return const SizedBox.shrink();
    _future ??= widget.entries[_sel].section!();
    final c = AppColors.of(context);
    return FutureBuilder<_Section?>(
      future: _future,
      builder: (ctx, snap) {
        final s = snap.data;
        if (s == null) return const Center(child: CircularProgressIndicator());
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (ctx, _) => LayoutBuilder(
            builder: (ctx, box) => ListView(
              // Nội dung nằm sát menu và không rộng quá một form.
              padding: EdgeInsets.fromLTRB(
                Gap.xl,
                Gap.xl,
                math.max(Gap.xl, box.maxWidth - Gap.xl - formMaxWidth),
                Gap.xxl,
              ),
              children: [
                Text(
                  s.title,
                  style: Theme.of(ctx).textTheme.headlineSmall
                      ?.copyWith(color: c.fg, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: Gap.lg),
                CardList(children: s.children(ctx)),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final c = AppColors.of(context);
    if (!wide) {
      return ListView(
        padding: formPadding(MediaQuery.sizeOf(context).width),
        children: [
          CardList(
            children: [
              for (var i = 0; i < widget.entries.length; i++)
                ListTile(
                  leading: IconBadge(
                    widget.entries[i].icon,
                    color: widget.entries[i].danger ? c.danger : null,
                  ),
                  title: Text(
                    widget.entries[i].title,
                    style: widget.entries[i].danger
                        ? TextStyle(color: c.danger, fontWeight: FontWeight.w600)
                        : null,
                  ),
                  subtitle: Text(widget.entries[i].subtitle),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  minVerticalPadding: Gap.md,
                  onTap: () => _tap(context, i, false),
                ),
            ],
          ),
          _linkRow(),
        ],
      );
    }
    // Material trong suốt: ListTile cần Material gần nhất để vẽ nền và hiệu ứng nhấn, kể cả khi nằm trong khung có màu.
    return Material(
      type: MaterialType.transparency,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _navWidth,
            child: ListView(
              padding: const EdgeInsets.all(Gap.md),
              children: [
                for (var i = 0; i < widget.entries.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.md),
                      ),
                      selected: i == _sel,
                      selectedTileColor: c.accentSoft,
                      leading: Icon(
                        widget.entries[i].icon,
                        color: widget.entries[i].danger
                            ? c.danger
                            : (i == _sel ? c.accent : c.muted),
                      ),
                      title: Text(
                        widget.entries[i].title,
                        style: TextStyle(
                          color: widget.entries[i].danger ? c.danger : null,
                          fontWeight: i == _sel || widget.entries[i].danger
                              ? FontWeight.w600
                              : null,
                        ),
                      ),
                      trailing: widget.entries[i].page != null
                          ? const Icon(Icons.open_in_new_rounded, size: 18)
                          : null,
                      onTap: () => _tap(context, i, true),
                    ),
                  ),
                _linkRow(),
              ],
            ),
          ),
          VerticalDivider(width: 1, color: c.line),
          Expanded(child: _pane(context)),
        ],
      ),
    );
  }
}

/// Cài đặt gom thành 7 menu: Tài khoản, Dữ liệu, Bảo mật, Chủ đề, Chung, Hỗ trợ, Giới thiệu.
/// Đang đăng nhập máy chủ thì thêm nút Đăng xuất dưới Giới thiệu. Dưới menu là hai nút tròn: GitHub và trang web.
class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key, required this.controller});
  final VaultController controller;

  /// Nhãn của một mức tự khóa (giây). Các mức nằm ở [LockPolicy.autoLockChoices].
  static String _lockLabel(int seconds) => switch (seconds) {
    LockPolicy.never => tr('Không tự khóa'),
    0 => tr('Ngay khi thoát app'),
    < 60 => tr('Sau {p0} giây', {'p0': seconds}),
    60 => tr('Sau 1 phút'),
    _ => tr('Sau {p0} phút', {'p0': seconds ~/ 60}),
  };

  static List<(int, String)> get _lockChoices => [
    for (final s in LockPolicy.autoLockChoices) (s, _lockLabel(s)),
  ];

  // ---------- Hộp thoại ----------

  Future<void> _pickLanguage(BuildContext context) async {
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Ngôn ngữ')),
        children: [
          for (final c in [
            ('system', tr('Hệ thống')),
            ('vi', 'Tiếng Việt'),
            ('en', 'English'),
          ])
            ListTile(
              title: Text(c.$2),
              trailing: controller.language == c.$1
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(ctx, c.$1),
            ),
        ],
      ),
    );
    if (v != null) await controller.setLanguage(v);
  }

  Future<void> _pickLock(BuildContext context) async {
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Tự khóa')),
        children: [
          for (final c in _lockChoices)
            ListTile(
              title: Text(c.$2),
              trailing: controller.lockAfterSeconds == c.$1
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(ctx, c.$1),
            ),
        ],
      ),
    );
    if (v == null || !context.mounted) return;
    if (v == LockPolicy.never &&
        controller.lockAfterSeconds != LockPolicy.never) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded),
          title: Text(tr('Tắt tự khóa?')),
          content: Text(
            tr(
              'Khóa mở kho sẽ được cất trên máy này để mở app là vào thẳng, không hỏi mật khẩu. Ai cầm được điện thoại đang mở khóa màn hình là xem được toàn bộ mật khẩu và mã 2FA của bạn. Chỉ nên chọn nếu điện thoại luôn có khóa màn hình và không ai khác dùng.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Giữ tự khóa')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Vẫn tắt')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await controller.setLockAfter(v);
  }

  Future<String?> _askPassword(
    BuildContext context,
    String title, {
    String? hint,
  }) async {
    final ctrl = TextEditingController();
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(hint),
              ),
            TextField(
              controller: ctrl,
              obscureText: true,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: tr('Mật khẩu kho')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Tiếp tục')),
          ),
        ],
      ),
    );
    // Không dispose ngay: hộp thoại còn đang chạy hiệu ứng đóng và vẫn dùng controller này.
    return (pw == null || pw.isEmpty) ? null : pw;
  }

  Future<void> _enableBio(BuildContext context) async {
    final pw = await _askPassword(
      context,
      tr('Nhập mật khẩu để bật mở khóa bằng {p0}', {
        'p0': VaultController.bioName,
      }),
    );
    if (pw == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final err = await controller.enableBiometric(pw);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          err ??
              tr('Đã bật mở khóa bằng {p0}', {'p0': VaultController.bioName}),
        ),
      ),
    );
  }

  Future<void> _setPassword(BuildContext context) async {
    final pw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _NewPasswordDialog()),
    );
    if (pw == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final err = await controller.setPassword(pw);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          err ?? tr('Đã đặt mật khẩu. Từ giờ app sẽ hỏi mật khẩu khi mở.'),
        ),
      ),
    );
  }

  Future<void> _changePassword(BuildContext context) async {
    final r = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(builder: (_) => const _ChangePasswordDialog()),
    );
    if (r == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final err = await controller.changeVaultPassword(r.$1, r.$2);
    messenger.showSnackBar(
      SnackBar(content: Text(err ?? tr('Đã đổi mật khẩu'))),
    );
  }

  Future<void> _recovery(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Tạo mã khôi phục mới?')),
        content: Text(
          tr('Mã cũ (nếu có) sẽ không dùng được nữa. Mã mới chỉ hiện một lần.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Tạo')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    // Mã khôi phục mở được cả kho: luôn hỏi lại.
    if (!await ensureVerified(context, controller, always: true) || !context.mounted) return;
    final key = await controller.newRecoveryKey();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Mã khôi phục')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Cất ở nơi an toàn, ngoài chiếc điện thoại này. Đây là cách duy nhất mở lại kho khi quên mật khẩu hoặc mất máy.',
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              key,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                fontFamily: Fonts.mono,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () =>
                copyText(ctx, key, what: tr('Đã chép mã khôi phục')),
            child: Text(tr('Chép')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Tôi đã lưu')),
          ),
        ],
      ),
    );
  }

  Future<void> _save(
    BuildContext context,
    String name,
    Uint8List bytes,
    String mime,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = await controller.external(
        () => FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime),
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            uri == null ? tr('Đã hủy') : tr('Đã lưu {p0}', {'p0': name}),
          ),
        ),
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Không lưu được: {p0}', {'p0': e}))),
      );
    }
  }

  Future<void> _export(BuildContext context) async {
    final groups =
        controller.data.items
            .where((i) => !i.inTrash && i.group.isNotEmpty)
            .map((i) => i.group)
            .toSet()
            .toList()
          ..sort();
    final choice = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(tr('Sao lưu mã hóa (.vkv)')),
                subtitle: Text(
                  controller.noPassword
                      ? tr(
                          'Chỉ mở lại được bằng mã khôi phục: tạo mã trước.',
                        )
                      : tr(
                          'An toàn. Chỉ VanKey mở được, cần mật khẩu hoặc mã khôi phục.',
                        ),
                ),
                onTap: () => Navigator.pop(ctx, 0),
              ),
              ListTile(
                leading: const Icon(Icons.qr_code_2),
                title: Text(tr('Mã QR cho Google Authenticator')),
                subtitle: Text(
                  tr('Hiện lần lượt các mã QR để nhập sang app khác.'),
                ),
                onTap: () => Navigator.pop(ctx, 3),
              ),
              ListTile(
                leading: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange,
                ),
                title: Text(tr('Xuất CSV không mã hóa')),
                subtitle: Text(
                  tr('Chứa mật khẩu và khóa 2FA dạng chữ thường.'),
                ),
                onTap: () => Navigator.pop(ctx, 1),
              ),
              ListTile(
                leading: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange,
                ),
                title: Text(tr('Xuất danh sách link 2FA không mã hóa')),
                subtitle: Text(tr('Để chuyển sang app 2FA khác.')),
                onTap: () => Navigator.pop(ctx, 2),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    // Bản sao lưu mã hóa theo thời gian không hỏi lại; mọi dạng đọc được thì lần nào cũng hỏi.
    if (!await ensureVerified(context, controller, always: choice != 0) || !context.mounted) return;
    if (choice == 0) {
      final bytes = await controller.backupBytes();
      if (context.mounted) {
        await _save(context, Storage.backupFileName, bytes, Storage.backupMime);
      }
      return;
    }

    if (choice == 3) {
      final items = controller.data.items.where((i) => !i.inTrash).toList();
      unawaited(pushPage(context, QrShowScreen.forGoogleAuthenticator(items)));
      return;
    }

    // Phạm vi: toàn bộ hoặc một nhóm.
    String? scope;
    if (groups.isNotEmpty && context.mounted) {
      scope = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(tr('Xuất phạm vi nào?')),
          children: [
            ListTile(
              title: Text(tr('Toàn bộ kho')),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final g in groups)
              ListTile(
                title: Text(tr('Thẻ: {p0}', {'p0': g})),
                onTap: () => Navigator.pop(ctx, g),
              ),
          ],
        ),
      );
      if (scope == null) return;
    }
    if (!context.mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Xuất không mã hóa?')),
        content: Text(
          tr(
            'File sẽ chứa bí mật của bạn ở dạng đọc được. Xóa file ngay sau khi dùng xong và không gửi qua kênh không an toàn.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Vẫn xuất')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final items = [
      for (final i in controller.data.items)
        if (scope == null || scope.isEmpty || i.group == scope) i,
    ];
    if (choice == 1) {
      await _save(
        context,
        'vankey-export.csv',
        Uint8List.fromList(utf8.encode(Exporters.csv(items))),
        'text/csv',
      );
    } else {
      await _save(
        context,
        'vankey-2fa.txt',
        Uint8List.fromList(utf8.encode(Exporters.otpauthLines(items))),
        'text/plain',
      );
    }
  }

  /// Đăng xuất: xóa kho trên máy này rồi về màn đăng nhập. Chưa đồng bộ được thì hỏi lại trước khi bỏ.
  Future<void> _signOut(BuildContext context) async {
    if (controller.busy) return;
    final ok = await confirmDialog(
      context,
      title: tr('Đăng xuất?'),
      message: tr(
        'App sẽ đồng bộ lần cuối, xóa kho trên máy này rồi quay về màn đăng nhập. Đăng nhập lại để tải kho về.',
      ),
      confirmLabel: tr('Đăng xuất'),
      danger: true,
    );
    if (!ok || !context.mounted) return;
    if (await controller.signOutCloudflare() || !context.mounted) return;
    final force = await confirmDialog(
      context,
      title: tr('Chưa đồng bộ được'),
      message: tr(
        'Nếu đăng xuất bây giờ, những thay đổi chưa lên máy chủ sẽ mất vĩnh viễn. Nên hủy, kiểm tra mạng rồi thử lại.',
      ),
      confirmLabel: tr('Vẫn đăng xuất'),
      danger: true,
    );
    if (force) await controller.signOutCloudflare(force: true);
  }

  // ---------- Các trang con ----------

  /// Dòng đầu trang Tài khoản: tên đang đăng nhập. Mất phiên (không đọc lại được từ kho khóa) thì vẫn hiện tên,
  /// bấm vào để đăng nhập lại.
  Widget _accountTile(BuildContext context) {
    final name = controller.accountName;
    final expired = name != null && controller.cfSession == null;
    return ListTile(
      leading: Icon(
        expired
            ? Icons.cloud_off_outlined
            : (name != null ? Icons.cloud_done_outlined : Icons.phone_android),
      ),
      title: Text(name ?? tr('Chỉ lưu trên máy này')),
      subtitle: Text(
        expired ? tr('Cần đăng nhập lại vào máy chủ.') : controller.syncLabel,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => pushPage(
        context,
        expired
            ? CloudflareLoginScreen(
                controller: controller,
                initialUsername: name,
              )
            : SyncScreen(controller: controller),
      ),
    );
  }

  Future<_Section?> _account(BuildContext context) async {
    // Không để màn chờ mãi nếu hệ thống không trả lời về vân tay.
    final bio =
        !controller.noPassword &&
        await controller.biometricAvailable().timeout(
          Timing.biometricProbe,
          onTimeout: () => false,
        );
    if (!context.mounted) return null;
    return _Section(
      tr('Tài khoản'),
      (ctx) => [
        _accountTile(ctx),
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: Text(tr('Máy chủ')),
          subtitle: Text(
            controller.isSelfHost
                ? tr('Self-host: {p0}', {'p0': controller.serverUrl})
                : ServerPolicy.officialName,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => pushPage(ctx, ServerScreen(controller: controller)),
        ),
        if (controller.noPassword)
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(tr('Đặt mật khẩu')),
            subtitle: Text(
              tr(
                'Hiện app mở thẳng, không hỏi gì. Đặt mật khẩu để bảo vệ kho.',
              ),
            ),
            onTap: () => _setPassword(ctx),
          )
        else ...[
          ListTile(
            leading: const Icon(Icons.password),
            title: Text(tr('Đổi mật khẩu kho')),
            onTap: () => _changePassword(ctx),
          ),
          if (bio)
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: Text(
                tr('Mở khóa bằng {p0}', {'p0': VaultController.bioName}),
              ),
              subtitle: Text(
                tr('Vẫn dùng được mật khẩu khi {p0} không nhận', {
                  'p0': VaultController.bioName,
                }),
              ),
              value: controller.biometricEnabled,
              onChanged: (v) =>
                  v ? _enableBio(ctx) : controller.disableBiometric(),
            ),
        ],
        ListTile(
          leading: const Icon(Icons.key),
          title: Text(tr('Mã khôi phục')),
          subtitle: Text(tr('Tạo mã mới (mã cũ sẽ hết hiệu lực)')),
          onTap: () => _recovery(ctx),
        ),
      ],
    );
  }

  Future<void> _demo(BuildContext context) => loadDemoData(context, controller);

  _Section _data(BuildContext context) => _Section(tr('Dữ liệu'), (ctx) {
    final trashed = controller.data.items.where((i) => i.inTrash).length;
    return [
      ListTile(
        leading: const Icon(Icons.sync),
        title: Text(tr('Đồng bộ')),
        subtitle: Text(controller.syncLabel),
        onTap: () => pushPage(ctx, SyncScreen(controller: controller)),
      ),
      ListTile(
        leading: const Icon(Icons.file_download_outlined),
        title: Text(tr('Nhập dữ liệu')),
        onTap: () => pushPage(ctx, ImportScreen(controller: controller)),
      ),
      ListTile(
        leading: const Icon(Icons.file_upload_outlined),
        title: Text(tr('Xuất và sao lưu')),
        onTap: () => _export(ctx),
      ),
      ListTile(
        leading: const Icon(Icons.science_outlined),
        title: Text(tr('Nạp dữ liệu mẫu')),
        subtitle: Text(tr('Thêm các mục giả để xem giao diện')),
        onTap: () => _demo(ctx),
      ),
      ListTile(
        leading: const Icon(Icons.layers_clear_outlined),
        title: Text(tr('Xóa dữ liệu mẫu')),
        subtitle: Text(
          tr('Chỉ xóa các mục giả đã nạp, không đụng mục của bạn'),
        ),
        onTap: () => removeDemoData(ctx, controller),
      ),
      ListTile(
        leading: const Icon(Icons.content_copy),
        title: Text(tr('Mục trùng lặp')),
        onTap: () => pushPage(ctx, DuplicatesScreen(controller: controller)),
      ),
      ListTile(
        leading: const Icon(Icons.delete_outline),
        title: Text(tr('Thùng rác')),
        subtitle: Text(tr('Tự xóa vĩnh viễn sau 30 ngày')),
        trailing: trashed > 0 ? Text('$trashed') : null,
        onTap: () => pushPage(ctx, TrashScreen(controller: controller)),
      ),
    ];
  });

  _Section _security(BuildContext context) => _Section(tr('Bảo mật'), (ctx) {
    final lockLabel = _lockChoices
        .firstWhere(
          (c) => c.$1 == controller.lockAfterSeconds,
          orElse: () => (
            controller.lockAfterSeconds,
            tr('{p0} giây', {'p0': controller.lockAfterSeconds}),
          ),
        )
        .$2;
    return [
      if (!controller.noPassword) ...[
        ListTile(
          leading: const Icon(Icons.lock_clock),
          title: Text(tr('Khóa ngay')),
          onTap: () {
            Navigator.of(ctx).popUntil((r) => r.isFirst);
            controller.lock();
          },
        ),
        // Dòng Tự khóa và cảnh báo (nếu đang tắt tự khóa) nằm chung một thẻ.
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: Text(tr('Tự khóa')),
              subtitle: Text(lockLabel),
              onTap: () => _pickLock(ctx),
            ),
            if (controller.lockAfterSeconds == LockPolicy.never)
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.md),
                child: Notice(
                  tr(
                    'Đang không tự khóa: ai cầm điện thoại đang mở là vào được kho. Nên chọn một mức tự khóa, nhất là khi đã bật mở bằng vân tay.',
                  ),
                  tone: NoticeTone.warn,
                  icon: Icons.warning_amber_rounded,
                ),
              ),
          ],
        ),
      ],
      if (Platform.isAndroid)
        SwitchListTile(
          secondary: const Icon(Icons.screenshot_monitor),
          title: Text(tr('Chặn chụp màn hình')),
          subtitle: Text(
            tr('Cũng che nội dung khi xem danh sách ứng dụng gần đây'),
          ),
          value: controller.blockScreenshots,
          onChanged: controller.setBlockScreenshots,
        ),
      ListTile(
        leading: const Icon(Icons.history),
        title: Text(tr('Lịch sử mở khóa')),
        onTap: () => pushPage(ctx, UnlockHistoryScreen(controller: controller)),
      ),
      ListTile(
        leading: const Icon(Icons.health_and_safety_outlined),
        title: Text(tr('Kiểm tra bảo mật')),
        onTap: () => pushPage(ctx, HealthScreen(controller: controller)),
      ),
      ListTile(
        leading: const Icon(Icons.notifications_none),
        title: Text(tr('Nhắc nhở')),
        onTap: () => pushPage(ctx, RemindersScreen(controller: controller)),
      ),
    ];
  });

  _Section _general(BuildContext context) => _Section(
    tr('Chung'),
    (ctx) => [
      ListTile(
        leading: const Icon(Icons.language),
        title: Text(tr('Ngôn ngữ')),
        subtitle: Text(
          controller.language == 'vi'
              ? 'Tiếng Việt'
              : (controller.language == 'en' ? 'English' : tr('Hệ thống')),
        ),
        onTap: () => _pickLanguage(ctx),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.apps_rounded),
        title: Text(tr('Hiện logo dịch vụ')),
        subtitle: Text(
          tr('Facebook, Google, GitHub... hiện logo thay cho chữ cái đầu'),
        ),
        value: controller.showLogos,
        onChanged: controller.setShowLogos,
      ),
      ListTile(
        leading: const Icon(Icons.password),
        title: Text(tr('Tạo mật khẩu')),
        onTap: () => pushPage(ctx, const GeneratorScreen()),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _menu(context),
  );

  Widget _menu(BuildContext context) {
    final entries = <_Entry>[
      _Entry(
        Icons.person_outline,
        tr('Tài khoản'),
        controller.noPassword ? tr('Không mật khẩu') : tr('Có mật khẩu'),
        section: () => _account(context),
      ),
      _Entry(
        Icons.storage_outlined,
        tr('Dữ liệu'),
        tr('Đồng bộ, nhập, xuất, thùng rác'),
        section: () async => _data(context),
      ),
      _Entry(
        Icons.shield_outlined,
        tr('Bảo mật'),
        tr('Tự khóa, kiểm tra, nhắc nhở'),
        section: () async => _security(context),
      ),
      _Entry(
        Icons.palette_outlined,
        tr('Chủ đề'),
        tr('Sáng, tối, màu nhấn'),
        page: () => ThemeScreen(controller: controller),
      ),
      _Entry(
        Icons.tune,
        tr('Chung'),
        tr('Ngôn ngữ, logo, tạo mật khẩu'),
        section: () async => _general(context),
      ),
      _Entry(
        Icons.help_outline,
        tr('Hỗ trợ'),
        tr('Câu hỏi thường gặp'),
        page: () => const HelpScreen(),
      ),
      _Entry(
        Icons.info_outline,
        tr('Giới thiệu'),
        tr('Phiên bản {p0}', {'p0': appVersion}),
        page: () => const AboutScreen(),
      ),
      if (controller.signedInToServer)
        _Entry(
          Icons.logout,
          tr('Đăng xuất'),
          controller.busy ? tr('Đang đồng bộ…') : controller.accountName ?? '',
          action: _signOut,
          danger: true,
        ),
    ];
    return _SettingsBody(
      controller: controller,
      entries: entries,
      links: [
        (SimpleIcons.github, 'GitHub', Uri.https('github.com', '/$releasesRepo')),
        if (Legal.siteUrl.isNotEmpty)
          (Icons.public, tr('Trang web'), Uri.parse(Legal.siteUrl)),
      ],
    );
  }
}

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
