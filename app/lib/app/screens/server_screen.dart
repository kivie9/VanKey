import 'package:material_ui/material_ui.dart';

import '../../core/sync/cloudflare_sync.dart';
import '../constants.dart';
import '../i18n.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/form_layout.dart';
import '../widgets/ui.dart';

/// Cấu hình máy chủ đồng bộ: máy chủ VanKey hoặc máy chủ tự dựng (self-host).
/// Mở từ màn đăng nhập và từ Cài đặt > Tài khoản. Đang đăng nhập thì chỉ xem:
/// đổi máy chủ phải đăng xuất trước, vì phiên và kho đang gắn với máy chủ hiện tại.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  late bool _selfHost = widget.controller.isSelfHost;
  late final _url = TextEditingController(text: widget.controller.customServerUrl ?? ServerPolicy.urlPrefill);
  late final _code = TextEditingController(text: widget.controller.serverInviteCode);
  late final List<_HeaderRow> _headers = [
    for (final e in widget.controller.serverHeaders.entries) _HeaderRow(e.key, e.value),
  ];
  bool _showCode = false;
  bool _showValues = false;
  bool _saving = false;

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    for (final h in _headers) {
      h.dispose();
    }
    super.dispose();
  }

  bool get _valid => !_saving && (!_selfHost || (VaultController.isAllowedServerUrl(_url.text) && _headersValid));

  bool get _headersValid => Iterable<int>.generate(_headers.length).every((i) => _nameError(i) == null && _valueError(i) == null);

  /// Lỗi của ô tên ở dòng [i]; dòng để trống hoàn toàn thì bỏ qua khi lưu.
  String? _nameError(int i) {
    final row = _headers[i];
    if (row.blank) return null;
    final name = row.name.text.trim();
    if (name.isEmpty) return tr('Chưa nhập tên');
    if (!CustomHeaders.nameAllowed(name)) return tr('Tên không hợp lệ hoặc do app tự đặt');
    if (_headers.take(i).any((h) => h.name.text.trim().toLowerCase() == name.toLowerCase())) return tr('Tên bị trùng');
    return null;
  }

  String? _valueError(int i) => CustomHeaders.valueAllowed(_headers[i].value.text.trim())
      ? null
      : tr('Chỉ dùng chữ không dấu, số và ký hiệu');

  /// Đã gõ gì đó ngoài "https://" mà địa chỉ vẫn không dùng được.
  String? get _urlError {
    final t = _url.text.trim();
    if (t.isEmpty || t == ServerPolicy.urlPrefill || VaultController.isAllowedServerUrl(t)) return null;
    return tr('Địa chỉ máy chủ phải bắt đầu bằng https://');
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await widget.controller.setServer(
      selfHostUrl: _selfHost ? _url.text : null,
      inviteCode: _selfHost ? _code.text : '',
      headers: {
        if (_selfHost)
          for (final h in _headers)
            if (!h.blank) h.name.text.trim(): h.value.text.trim(),
      },
    );
    if (mounted) Navigator.of(context).pop();
  }

  Widget _option({required bool selfHost, required String title, required String subtitle}) {
    final selected = _selfHost == selfHost;
    final colors = AppColors.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: Gap.md),
      child: ListTile(
        selected: selected,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? colors.accent : colors.muted,
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: () => setState(() => _selfHost = selfHost),
      ),
    );
  }

  List<Widget> _editor() => [
    _option(
      selfHost: false,
      title: ServerPolicy.officialName,
      subtitle: tr('Máy chủ VanKey. Không cần cấu hình gì thêm.'),
    ),
    _option(
      selfHost: true,
      title: tr('Tự dựng máy chủ (self-host)'),
      subtitle: tr('Dùng máy chủ Cloudflare của riêng bạn. Bạn nhập địa chỉ máy chủ.'),
    ),
    if (_selfHost) ...[
      const SizedBox(height: Gap.sm),
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: tr('Địa chỉ máy chủ'),
          helperText: tr('Ví dụ: https://vankey.ten-ban.workers.dev'),
          helperMaxLines: 2,
          errorText: _urlError,
          errorMaxLines: 2,
        ),
      ),
      const SizedBox(height: Gap.md),
      TextField(
        controller: _code,
        obscureText: !_showCode,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: tr('Mã mời (nếu máy chủ yêu cầu)'),
          helperText: tr('Chỉ dùng khi tạo tài khoản. Bỏ trống nếu không có.'),
          helperMaxLines: 2,
          suffixIcon: IconButton(
            tooltip: _showCode ? tr('Ẩn') : tr('Hiện'),
            icon: Icon(_showCode ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _showCode = !_showCode),
          ),
        ),
      ),
      ..._headerEditor(),
    ],
  ];

  List<Widget> _headerEditor() {
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: Gap.xl),
      Row(
        children: [
          Expanded(child: Text(tr('Tham số tùy chỉnh'), style: text.titleSmall)),
          if (_headers.isNotEmpty)
            IconButton(
              tooltip: _showValues ? tr('Ẩn') : tr('Hiện'),
              icon: Icon(_showValues ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _showValues = !_showValues),
            ),
        ],
      ),
      const SizedBox(height: Gap.xs),
      Text(
        tr('Gửi kèm mọi yêu cầu tới máy chủ của bạn dưới dạng HTTP header, ví dụ token để qua Cloudflare Access.'),
        style: text.bodySmall,
      ),
      for (var i = 0; i < _headers.length; i++)
        Padding(
          key: ObjectKey(_headers[i]),
          padding: const EdgeInsets.only(top: Gap.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _headers[i].name,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: tr('Tên'), errorText: _nameError(i), errorMaxLines: 3),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _headers[i].value,
                  obscureText: !_showValues,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: tr('Giá trị'), errorText: _valueError(i), errorMaxLines: 3),
                ),
              ),
              IconButton(
                tooltip: tr('Xóa'),
                icon: const Icon(Icons.close),
                onPressed: () {
                  final row = _headers[i];
                  setState(() => _headers.removeAt(i));
                  // Ô nhập còn dùng controller tới hết khung hình này.
                  WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
                },
              ),
            ],
          ),
        ),
      const SizedBox(height: Gap.sm),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _headers.length < CustomHeaders.maxCount ? () => setState(() => _headers.add(_HeaderRow())) : null,
          icon: const Icon(Icons.add, size: 18),
          label: Text(tr('Thêm tham số')),
        ),
      ),
    ];
  }

  List<Widget> _readOnly() {
    final c = widget.controller;
    return [
      SectionCard(
        children: [
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: Text(tr('Loại máy chủ')),
            subtitle: Text(c.isSelfHost ? tr('Tự dựng máy chủ (self-host)') : ServerPolicy.officialName),
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: Text(tr('Địa chỉ máy chủ')),
            subtitle: SelectableText(c.serverUrl),
          ),
          if (c.serverHeaders.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.tune),
              title: Text(tr('Tham số tùy chỉnh')),
              // Chỉ hiện tên: giá trị có thể là token.
              subtitle: Text(c.serverHeaders.keys.join(', ')),
            ),
        ],
      ),
      const SizedBox(height: Gap.lg),
      Notice(tr('Đang đăng nhập máy chủ này. Muốn đổi máy chủ thì đăng xuất trước.'), icon: Icons.info_outline),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller.syncChanges,
    builder: (context, _) {
      final signedIn = widget.controller.signedInToServer;
      return Scaffold(
        appBar: AppBar(title: Text(tr('Máy chủ'))),
        body: ListView(
          padding: formPadding(MediaQuery.sizeOf(context).width),
          children: signedIn ? _readOnly() : _editor(),
        ),
        // Nút Lưu dính đáy: thêm nhiều tham số vẫn không bị đẩy khuất.
        bottomNavigationBar: signedIn
            ? null
            : FormBar(
                padding: const EdgeInsets.all(Gap.lg),
                child: FilledButton(onPressed: _valid ? _save : null, child: Text(tr('Lưu'))),
              ),
      );
    },
  );
}

/// Một dòng tên và giá trị đang sửa.
class _HeaderRow {
  _HeaderRow([String name = '', String value = ''])
    : name = TextEditingController(text: name),
      value = TextEditingController(text: value);
  final TextEditingController name;
  final TextEditingController value;

  bool get blank => name.text.trim().isEmpty && value.text.trim().isEmpty;

  void dispose() {
    name.dispose();
    value.dispose();
  }
}
