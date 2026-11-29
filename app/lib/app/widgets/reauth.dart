import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import '../vault_controller.dart';
import 'ui.dart';

/// Chỉ một lượt xác thực mỗi lúc: bấm liên tiếp không chồng thêm hộp thoại hay lời nhắc sinh trắc.
bool _asking = false;

/// Hỏi lại danh tính trước thao tác nhạy cảm (xem hoặc chép bí mật, sửa, xóa, xuất). `true` = được làm tiếp.
/// Ưu tiên Windows Hello / vân tay của máy; chưa thiết lập, bị hủy hoặc lỗi thì nhập mật khẩu kho.
/// [always]: hỏi cả khi vừa xác thực xong.
Future<bool> ensureVerified(BuildContext context, VaultController c, {bool always = false}) async {
  if (!c.canReauthenticate) return true;
  if (!always && c.recentlyVerified) return true;
  if (_asking) return false;
  _asking = true;
  try {
    var ok = await c.reauthWithBiometric();
    if (!ok) {
      if (!context.mounted || c.phase != Phase.unlocked) return false;
      ok = await showDialog<bool>(context: context, builder: (_) => _ReauthDialog(controller: c)) ?? false;
    }
    // Kho có thể đã tự khóa trong lúc chờ.
    return ok && c.phase == Phase.unlocked;
  } finally {
    _asking = false;
  }
}

class _ReauthDialog extends StatefulWidget {
  const _ReauthDialog({required this.controller});
  final VaultController controller;

  @override
  State<_ReauthDialog> createState() => _ReauthDialogState();
}

class _ReauthDialogState extends State<_ReauthDialog> {
  final _text = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;
  bool _device = false; // máy hỏi được Windows Hello / vân tay: hiện nút để thử lại

  @override
  void initState() {
    super.initState();
    widget.controller.deviceAuthAvailable().then((v) {
      if (mounted && v) setState(() => _device = true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Kho tự khóa giữa chừng thì hộp thoại đã bị đóng: không pop thêm màn nào nữa.
  void _close(bool ok) {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context, ok);
  }

  Future<void> _submit() async {
    if (_busy || _text.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.controller.reauthWithSecret(_text.text);
    if (error == null) return _close(true);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
        _text.clear();
      });
    }
  }

  Future<void> _biometric() async {
    if (_busy) return;
    setState(() => _busy = true);
    if (await widget.controller.reauthWithBiometric()) return _close(true);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Xác thực để tiếp tục')),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _text,
              autofocus: true,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: tr('Mật khẩu kho hoặc mã khôi phục'),
                suffixIcon: IconButton(
                  tooltip: _show ? tr('Ẩn') : tr('Hiện'),
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Gap.md), child: Notice(_error!, tone: NoticeTone.error, icon: Icons.error_outline)),
            if (_device) ...[
              const SizedBox(height: Gap.md),
              OutlinedButton.icon(onPressed: _busy ? null : _biometric, icon: const Icon(Icons.fingerprint), label: Text(tr('Dùng {p0}', {'p0': VaultController.bioName}))),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => _close(false), child: Text(tr('Hủy'))),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(tr('Xác nhận')),
          ),
        ],
      );
}
