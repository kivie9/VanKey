import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/errors.dart';
import '../../core/vault/models.dart';
import '../../core/vault/restore.dart';
import '../i18n.dart';
import '../isolate_ops.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/common.dart';
import '../widgets/form_layout.dart';

/// Đuôi tên cho mục lấy từ file sao lưu khi kho đang dùng có bản khác của cùng mục.
String _copySuffix() => tr('(bản sao lưu)');

/// Mọi đuôi từng dùng, để đổi ngôn ngữ rồi khôi phục lại vẫn không tạo bản trùng.
const _allSuffixes = ['(bản sao lưu)', '(from backup)'];

/// Khôi phục từ file sao lưu mã hóa (.vkv): mở file, xem trước, rồi **thêm** vào kho đang dùng.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key, required this.controller, required this.bytes, this.read = isoReadBackup});
  final VaultController controller;
  final Uint8List bytes;

  /// Mở file sao lưu (test thay bằng bản không chạy isolate).
  final Future<Map<String, dynamic>> Function(Uint8List bytes, String secret) read;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _secret = TextEditingController();
  VaultData? _backup;
  String? _error;
  bool _busy = false;
  bool _show = false;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_busy || _secret.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    VaultData? data;
    String? error;
    try {
      data = VaultData.fromJson(await widget.read(widget.bytes, _secret.text));
    } on AuthenticationFailedException {
      error = tr('Mật khẩu hoặc mã khôi phục không mở được file này.');
    } on UnsupportedVersionException {
      error = tr('File này do bản VanKey mới hơn tạo ra. Hãy cập nhật app.');
    } on VaultException {
      error = tr('File sao lưu bị hỏng hoặc không phải của VanKey.');
    }
    if (!mounted) return;
    if (data != null) _secret.clear();
    setState(() {
      _busy = false;
      _backup = data;
      _error = error;
    });
  }

  RestoreResult _merge(VaultData current) => restoreBackup(
        current: current,
        backup: _backup!,
        clock: widget.controller.clock,
        copySuffix: _copySuffix(),
        knownSuffixes: _allSuffixes,
      );

  void _apply() {
    var done = 0;
    // Gộp lại trên dữ liệu mới nhất: đồng bộ có thể đã đổi kho từ lúc xem trước.
    widget.controller.mutate((d) {
      final r = _merge(d);
      done = r.changed;
      return r.data;
    });
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(tr('Đã khôi phục {p0} mục', {'p0': done}))));
  }

  @override
  Widget build(BuildContext context) {
    final preview = _backup == null ? null : _merge(widget.controller.data);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Khôi phục từ bản sao lưu'))),
      body: ListView(
        padding: formPadding(MediaQuery.sizeOf(context).width),
        children: [
          if (preview == null) ...[
            Text(tr('Nhập mật khẩu kho hoặc mã khôi phục của lúc tạo file này. Đổi mật khẩu sau đó không đổi file cũ.')),
            const SizedBox(height: Gap.lg),
            TextField(
              controller: _secret,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _open(),
              decoration: InputDecoration(
                labelText: tr('Mật khẩu hoặc mã khôi phục'),
                suffixIcon: IconButton(
                  tooltip: _show ? tr('Ẩn') : tr('Hiện'),
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            const SizedBox(height: Gap.lg),
            FilledButton(
              onPressed: _busy || _secret.text.isEmpty ? null : _open,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_busy ? tr('Đang mở file…') : tr('Mở file')),
              ),
            ),
            if (_error != null) ErrorText(_error!),
          ] else ...[
            Text(
              preview.changed == 0 ? tr('Không có gì cần khôi phục.') : tr('Sẽ khôi phục {p0} mục', {'p0': preview.changed}),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: Gap.md),
            if (preview.added > 0) Text(tr('• {p0} mục đang thiếu sẽ được thêm lại', {'p0': preview.added})),
            if (preview.untrashed > 0) Text(tr('• {p0} mục sẽ được đưa ra khỏi thùng rác', {'p0': preview.untrashed})),
            if (preview.copies > 0)
              Text(tr('• {p0} mục khác nội dung hiện tại sẽ được thêm thành bản riêng', {'p0': preview.copies})),
            if (preview.skipped > 0) Text(tr('• {p0} mục được bỏ qua (đã có, hoặc nằm trong thùng rác của file)', {'p0': preview.skipped})),
            const SizedBox(height: Gap.md),
            Text(tr('Các mục đang dùng không bị sửa hay xóa.')),
          ],
        ],
      ),
      bottomNavigationBar: preview == null
          ? null
          : FormBar(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: preview.changed == 0 ? null : _apply,
                child: Padding(padding: const EdgeInsets.all(12), child: Text(tr('Khôi phục'))),
              ),
            ),
    );
  }
}
