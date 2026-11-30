part of 'settings_tab.dart';

/// Các dạng xuất dữ liệu ở trang Cài đặt.
enum _ExportKind { backup, googleAuthQr, csv, otpauthLines }

/// Hộp thoại và thao tác của trang Cài đặt (ngôn ngữ, tự khóa, mật khẩu, mã khôi phục, xuất, đăng xuất).
extension _SettingsActions on SettingsTab {

  Future<void> _pickLanguage(BuildContext context) async {
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Ngôn ngữ')),
        children: [
          for (final code in LangCode.choices)
            ListTile(
              title: Text(LangCode.label(code)),
              trailing: controller.language == code
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(ctx, code),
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
          for (final c in SettingsTab._lockChoices)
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
                padding: const EdgeInsets.only(bottom: Gap.sm),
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
    messenger.showMessage(err ?? tr('Đã bật mở khóa bằng {p0}', {'p0': VaultController.bioName}));
  }

  Future<void> _setPassword(BuildContext context) async {
    final pw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _NewPasswordDialog()),
    );
    if (pw == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final err = await controller.setPassword(pw);
    messenger.showMessage(err ?? tr('Đã đặt mật khẩu. Từ giờ app sẽ hỏi mật khẩu khi mở.'));
  }

  Future<void> _changePassword(BuildContext context) async {
    final r = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(builder: (_) => const _ChangePasswordDialog()),
    );
    if (r == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final err = await controller.changeVaultPassword(r.$1, r.$2);
    messenger.showMessage(err ?? tr('Đã đổi mật khẩu'));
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
            const SizedBox(height: Gap.md),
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
      messenger.showMessage(uri == null ? tr('Đã hủy') : tr('Đã lưu {p0}', {'p0': name}));
    } on Object catch (e) {
      messenger.showMessage(tr('Không lưu được: {p0}', {'p0': e}));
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
    final choice = await showModalBottomSheet<_ExportKind>(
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
                onTap: () => Navigator.pop(ctx, _ExportKind.backup),
              ),
              ListTile(
                leading: const Icon(Icons.qr_code_2),
                title: Text(tr('Mã QR cho Google Authenticator')),
                subtitle: Text(
                  tr('Hiện lần lượt các mã QR để nhập sang app khác.'),
                ),
                onTap: () => Navigator.pop(ctx, _ExportKind.googleAuthQr),
              ),
              ListTile(
                leading: Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.of(ctx).warn,
                ),
                title: Text(tr('Xuất CSV không mã hóa')),
                subtitle: Text(
                  tr('Chứa mật khẩu và khóa 2FA dạng chữ thường.'),
                ),
                onTap: () => Navigator.pop(ctx, _ExportKind.csv),
              ),
              ListTile(
                leading: Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.of(ctx).warn,
                ),
                title: Text(tr('Xuất danh sách link 2FA không mã hóa')),
                subtitle: Text(tr('Để chuyển sang app 2FA khác.')),
                onTap: () => Navigator.pop(ctx, _ExportKind.otpauthLines),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    // Bản sao lưu mã hóa theo thời gian không hỏi lại; mọi dạng đọc được thì lần nào cũng hỏi.
    if (!await ensureVerified(context, controller, always: choice != _ExportKind.backup) || !context.mounted) return;
    if (choice == _ExportKind.backup) {
      final bytes = await controller.backupBytes();
      if (context.mounted) {
        await _save(context, Storage.backupFileName, bytes, Storage.backupMime);
      }
      return;
    }

    if (choice == _ExportKind.googleAuthQr) {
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
    if (choice == _ExportKind.csv) {
      await _save(
        context,
        Storage.csvExportName,
        Uint8List.fromList(utf8.encode(Exporters.csv(items))),
        Storage.csvMime,
      );
    } else {
      await _save(
        context,
        Storage.otpauthExportName,
        Uint8List.fromList(utf8.encode(Exporters.otpauthLines(items))),
        Storage.textMime,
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
}
