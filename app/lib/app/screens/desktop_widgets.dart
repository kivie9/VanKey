part of 'desktop_home.dart';

// Các widget nhỏ của giao diện máy tính: thanh trên, dòng điều hướng, tiêu đề nhóm, nút chọn đoạn.

/// Thanh trên: tên app, trạng thái đồng bộ, nhắc nhở, xem nhanh 2FA, khóa.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});
  final VaultController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final (syncLabel, dot) = switch (c.syncStatus) {
      SyncStatus.off => (tr('Chỉ trên máy này'), colors.muted),
      SyncStatus.syncing => (tr('Đang đồng bộ…'), colors.warn),
      SyncStatus.error => (tr('Lỗi đồng bộ'), colors.danger),
      SyncStatus.idle =>
        c.conflicts.isEmpty
            ? (tr('Đã đồng bộ'), colors.success)
            : (tr('Có xung đột'), colors.warn),
    };
    final compact = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: Gap.md),
      ),
      foregroundColor: WidgetStatePropertyAll(colors.muted),
      textStyle: WidgetStatePropertyAll(text.labelMedium),
    );
    return Container(
      height: 48,
      color: _surfaces(context).side,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          const AppLogo(size: 22),
          const SizedBox(width: 10),
          Text(
            AppInfo.name,
            style: text.titleMedium?.copyWith(fontFamily: Fonts.head),
          ),
          const Spacer(),
          TextButton.icon(
            style: compact,
            icon: Icon(Icons.circle, size: 9, color: dot),
            label: Text(syncLabel),
            onPressed: () => pushPage(context, SyncScreen(controller: c)),
          ),
          Clock(
            builder: (context, now) {
              final n = pendingAlerts(
                c.data.items,
                now,
                snoozedUntil: c.snoozed,
              ).length;
              return IconButton(
                tooltip: tr('Nhắc nhở'),
                icon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  child: const Icon(Icons.notifications_none, size: 20),
                ),
                onPressed: () =>
                    pushPage(context, RemindersScreen(controller: c)),
              );
            },
          ),
          TextButton.icon(
            style: compact,
            icon: const Icon(Icons.bolt, size: 18),
            label: Text(tr('Xem nhanh 2FA')),
            onPressed: () => pushPage(context, QuickViewScreen(controller: c)),
          ),
          // Không đặt mật khẩu thì khóa cũng vô nghĩa (VaultController.lock bỏ qua).
          if (!c.noPassword)
            TextButton.icon(
              style: compact,
              icon: const Icon(Icons.lock_outline, size: 18),
              label: Text(tr('Khóa ngay')),
              onPressed: c.lock,
            ),
        ],
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    this.icon,
    this.leading,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });
  final IconData? icon;

  /// Logo thay cho icon (ví dụ logo chữ cái của thẻ).
  final Widget? leading;
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final color = selected ? c.accent : c.muted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected
              ? c.accent.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(Radii.sm),
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            borderRadius: BorderRadius.circular(Radii.sm),
            hoverColor: c.accent.withValues(alpha: 0.08),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  leading ?? Icon(icon, size: 18, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (count != null) Text('$count', style: text.labelSmall),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiêu đề nhóm trong lưới: mũi tên thu gọn, tên chữ hoa, số mục ở cuối dòng.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader(
    this.label, {
    required this.count,
    required this.collapsed,
    required this.onTap,
  });
  final String label;
  final int count;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.lg, 14, Gap.lg, Gap.sm),
        child: Row(
          children: [
            Icon(
              collapsed ? Icons.chevron_right : Icons.expand_more,
              size: 16,
              color: c.muted,
            ),
            const SizedBox(width: Gap.xs),
            Expanded(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(letterSpacing: 0.9),
              ),
            ),
            Text('$count', style: text.labelSmall),
          ],
        ),
      ),
    );
  }
}

/// Nhóm nút chọn một, kiểu gọn của prototype.
class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: label,
      child: Material(
        color: _surfaces(context).side,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (v, name) in options)
                Semantics(
                  selected: v == value,
                  button: true,
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    borderRadius: BorderRadius.circular(7),
                    onTap: () => onChanged(v),
                    child: Ink(
                      decoration: BoxDecoration(
                        color: v == value
                            ? c.accent.withValues(alpha: 0.12)
                            : null,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: Gap.md,
                        vertical: 7,
                      ),
                      child: Text(
                        name,
                        style: text.labelMedium?.copyWith(
                          color: v == value ? c.accent : c.muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
