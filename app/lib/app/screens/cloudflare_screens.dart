import 'package:material_ui/material_ui.dart';

import '../widgets/secret_field.dart';
import '../widgets/terms_consent.dart';
import '../constants.dart';
import '../../core/sync/cloudflare_sync.dart';
import '../i18n.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/auth_shell.dart';
import '../widgets/ui.dart';
import '../widgets/form_layout.dart';
import '../format.dart';
import '../widgets/common.dart';

/// Đăng nhập / đăng ký tài khoản máy chủ Cloudflare cho kho đang có trên máy (bật đồng bộ từ Cài đặt).
/// [join] = mở kho bằng mật khẩu kho hoặc mã khôi phục riêng, dùng khi mật khẩu tài khoản không mở được kho.
class CloudflareLoginScreen extends StatefulWidget {
  const CloudflareLoginScreen({
    super.key,
    required this.controller,
    this.join = false,
    this.initialUrl,
    this.initialUsername,
    this.initialRegister = false,
  });
  final VaultController controller;
  final bool join;
  final String? initialUrl;
  final String? initialUsername;

  /// Mở sẵn ở chế độ tạo tài khoản (tạo lại tài khoản cho kho đang có).
  final bool initialRegister;

  @override
  State<CloudflareLoginScreen> createState() => _CloudflareLoginScreenState();
}

class _CloudflareLoginScreenState extends State<CloudflareLoginScreen> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _vault = TextEditingController();
  final _registerCode = TextEditingController();
  bool _register = false;
  bool _agreed = false;
  bool _useRecovery = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _url.text = widget.initialUrl ?? widget.controller.serverUrl;
    // Mã mời đã cấu hình chỉ dùng cho đúng máy chủ đó.
    if (_url.text == widget.controller.serverUrl) {
      _registerCode.text = widget.controller.serverInviteCode;
    }
    _user.text = widget.initialUsername ?? '';
    _register = widget.initialRegister;
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    _vault.dispose();
    _registerCode.dispose();
    super.dispose();
  }

  bool get _valid =>
      VaultController.isAllowedServerUrl(_url.text) &&
      AccountPolicy.checkUsername(_user.text, registering: _register && !widget.join) != null &&
      (_register && !widget.join
          ? AccountPolicy.checkNewPassword(_password.text) == null
          : _password.text.isNotEmpty) &&
      (!_register || widget.join || _agreed) &&
      (!widget.join || _vault.text.isNotEmpty);

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = widget.controller;
    if (widget.join) {
      final err = await c.joinFromCloud(
        url: _url.text,
        username: _user.text,
        accountPassword: _password.text,
        vaultPassphrase: _useRecovery ? null : _vault.text,
        recoveryKey: _useRecovery ? _vault.text : null,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = err;
      });
      // Controller đã chuyển sang màn chính, màn này tự bị thay thế.
      if (err == null && Navigator.of(context).canPop()) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
      return;
    }
    await _connect();
  }

  /// Nối kho trên máy với tài khoản, hỏi thêm người dùng khi cần cho tới khi xong hoặc bị hủy.
  Future<void> _connect() async {
    var uploadConfirmed = false;
    String? vaultPassword;
    while (true) {
      final result = await widget.controller.connectServer(
        url: _url.text,
        username: _user.text,
        password: _password.text,
        register: _register,
        registerCode: _registerCode.text,
        uploadConfirmed: uploadConfirmed,
        vaultPassword: vaultPassword,
      );
      if (!mounted) return;
      switch (result) {
        case ConnectNeedsUploadConfirm():
          uploadConfirmed = await _confirmUpload();
          if (!uploadConfirmed || !mounted) return _stop();
        case ConnectNeedsVaultPassword(:final onServer):
          vaultPassword = await _askVaultPassword(onServer);
          if (vaultPassword == null || !mounted) return _stop();
        case ConnectFailed(:final message):
          return _stop(message);
        case ConnectDone():
          // Điều người dùng cần biết để còn mở được kho thì dùng hộp thoại, không để trôi theo thanh thông báo.
          final notes = [
            if (result.passwordChanged) tr('Từ giờ mở kho trên máy này bằng mật khẩu bạn vừa nhập.'),
            if (result.recoveryChanged)
              tr('Mã khôi phục của kho đã đổi theo máy chủ. Nếu bạn từng tạo mã mới trên máy này, mã đó không còn dùng được: hãy tạo mã khôi phục mới trong Cài đặt.'),
          ];
          if (notes.isNotEmpty) await _showConnected(notes.join('\n\n'));
          if (!mounted) return;
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pop();
          messenger.showMessage(result.syncError ?? tr('Đã kết nối'));
          return;
      }
    }
  }

  void _stop([String? error]) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _showConnected(String message) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Đã kết nối')),
      scrollable: true,
      content: Text(message),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Đã hiểu')))],
    ),
  );

  Future<bool> _confirmUpload() => confirmDialog(
    context,
    title: tr('Tải kho trên máy này lên?'),
    message: tr(
      'Kho trên máy này sẽ được tải lên {p0}, tài khoản {p1}. Hãy kiểm tra đúng máy chủ và tên đăng nhập. Nếu bạn dùng nhiều máy, nên làm ở máy có dữ liệu và mật khẩu mới nhất. Mục đã xóa mà máy này chưa biết có thể xuất hiện lại.',
      {'p0': _url.text.trim(), 'p1': AccountPolicy.normalizeUsername(_user.text) ?? _user.text},
    ),
    confirmLabel: tr('Tải lên'),
  );

  Future<String?> _askVaultPassword(bool onServer) async {
    final text = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hai mật khẩu đang khác nhau')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              onServer
                  ? tr('Kho trên máy chủ đang dùng mật khẩu khác mật khẩu tài khoản. Nhập mật khẩu của kho đó. Mật khẩu tài khoản sẽ đổi theo, và các thiết bị khác phải đăng nhập lại.')
                  : tr('Kho trên máy này đang dùng mật khẩu khác mật khẩu tài khoản. Nhập mật khẩu mở kho trên máy này. Mật khẩu tài khoản sẽ đổi theo, và các thiết bị khác phải đăng nhập lại.'),
            ),
            const SizedBox(height: Gap.md),
            SecretField(controller: text, autofocus: true, decoration: InputDecoration(labelText: tr('Mật khẩu kho'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Hủy'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, text.text), child: Text(tr('Đổi mật khẩu tài khoản'))),
        ],
      ),
    );
    // Không dispose ngay: hộp thoại còn đang chạy hiệu ứng đóng.
    return (value == null || value.isEmpty) ? null : value;
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool secret = false,
    TextInputType? type,
    String? helper,
    String? error,
  }) {
    final decoration = InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 3,
      errorText: error,
      errorMaxLines: 3,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: secret
          ? SecretField(controller: c, decoration: decoration, onChanged: (_) => setState(() {}))
          : TextField(
              controller: c,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: type,
              onChanged: (_) => setState(() {}),
              decoration: decoration,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => AuthShell(
    compactHeader: true,
    maxWidth: 460,
    children: [
      // Khung đăng nhập không có thanh tiêu đề nên nút quay lại và tiêu đề nằm trong form.
      if (Navigator.of(context).canPop())
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text(tr('Quay lại')),
          ),
        ),
      const SizedBox(height: Gap.md),
      Text(
        widget.join
            ? tr('Đăng nhập tài khoản có sẵn')
            : (_register
                  ? tr('Tạo tài khoản máy chủ')
                  : tr('Đăng nhập máy chủ')),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: Gap.lg),
      Notice(
        widget.join
            ? tr(
                'Đăng nhập bằng mật khẩu tài khoản, rồi nhập mật khẩu hoặc mã khôi phục của kho để mở kho đã đồng bộ.',
              )
            : tr(
                'Máy chủ chỉ giữ bản đã mã hóa của kho. Nên dùng cùng mật khẩu với mật khẩu kho để máy khác đăng nhập là mở được kho.',
              ),
        icon: Icons.cloud_outlined,
      ),
      const SizedBox(height: Gap.lg),
      _field(
        _url,
        tr('Địa chỉ máy chủ'),
        type: TextInputType.url,
        helper: tr('Ví dụ: https://vankey.ten-ban.workers.dev'),
      ),
      _field(_user, tr('Tên đăng nhập'), error: AccountPolicy.usernameFieldError(_user.text, registering: _register && !widget.join)),
      _field(
        _password,
        _register && !widget.join
            ? tr('Mật khẩu tài khoản (từ {p0} ký tự)', {
                'p0': AccountPolicy.minPasswordLength,
              })
            : tr('Mật khẩu tài khoản'),
        secret: true,
        helper: _register && !widget.join ? tr('Dùng mật khẩu đang mở kho trên máy này.') : null,
      ),
      if (_register && !widget.join)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.md),
          child: NewPasswordHint(_password.text),
        ),
      if (widget.join) ...[
        _field(
          _vault,
          _useRecovery ? tr('Mã khôi phục của kho') : tr('Mật khẩu của kho'),
          secret: !_useRecovery,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() {
              _useRecovery = !_useRecovery;
              _vault.clear();
            }),
            child: Text(
              _useRecovery ? tr('Dùng mật khẩu kho') : tr('Dùng mã khôi phục'),
            ),
          ),
        ),
      ] else
        SectionCard(
          children: [
            SwitchListTile(
              title: Text(tr('Tạo tài khoản mới')),
              subtitle: Text(
                tr('Bật nếu bạn chưa có tài khoản trên máy chủ này'),
              ),
              value: _register,
              onChanged: (v) => setState(() => _register = v),
            ),
          ],
        ),
      if (!widget.join && _register) ...[
        const SizedBox(height: Gap.lg),
        _field(
          _registerCode,
          tr('Mã mời (nếu máy chủ yêu cầu)'),
          secret: true,
          helper: tr('Chủ máy chủ đặt mã này. Bỏ trống nếu không có.'),
        ),
        const SizedBox(height: Gap.md),
        TermsConsent(
          value: _agreed,
          onChanged: (v) => setState(() => _agreed = v),
        ),
      ],
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: Gap.sm),
          child: Notice(
            _error!,
            tone: NoticeTone.error,
            icon: Icons.error_outline,
          ),
        ),
      const SizedBox(height: Gap.xl),
      FilledButton(
        onPressed: _valid && !_busy ? _submit : null,
        child: Padding(
          padding: EdgeInsets.zero,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(
                  widget.join
                      ? tr('Tải kho về')
                      : (_register ? tr('Tạo tài khoản') : tr('Đăng nhập')),
                ),
        ),
      ),
    ],
  );
}

/// Thiết bị đã đăng nhập vào tài khoản; gỡ từ xa một thiết bị bị mất.
class CloudflareDevicesScreen extends StatefulWidget {
  const CloudflareDevicesScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  State<CloudflareDevicesScreen> createState() =>
      _CloudflareDevicesScreenState();
}

class _CloudflareDevicesScreenState extends State<CloudflareDevicesScreen> {
  late Future<List<CloudflareDevice>> _future = widget.controller
      .cloudflareDevices();

  Future<void> _revoke(CloudflareDevice d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Gỡ thiết bị "{p0}"?', {'p0': d.name})),
        content: Text(
          tr(
            'Thiết bị này sẽ mất quyền truy cập ngay. Nếu nghi bị lộ, đổi mật khẩu kho sau đó.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Gỡ')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.controller.revokeCloudflareDevice(d.id);
      if (mounted) {
        setState(() => _future = widget.controller.cloudflareDevices());
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showMessage(tr('Không gỡ được: {p0}', {'p0': e}));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Thiết bị đã đăng nhập'))),
    body: FutureBuilder<List<CloudflareDevice>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(Gap.xl),
              child: Text(tr('Không tải được danh sách thiết bị.')),
            ),
          );
        }
        final list = snap.data!;
        return ListView(
          padding: formPadding(
            MediaQuery.sizeOf(context).width,
            EdgeInsets.zero,
          ),
          children: [
            if (list.length == 1)
              Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: Notice(
                  tr('Chỉ có một thiết bị đăng nhập. Mất máy này và quên mật khẩu thì khó lấy lại dữ liệu: đăng nhập thêm một thiết bị, hoặc xuất bản sao lưu.'),
                  tone: NoticeTone.warn,
                  icon: Icons.warning_amber_rounded,
                ),
              ),
            for (final d in list)
              ListTile(
                leading: Icon(
                  d.current ? Icons.smartphone : Icons.devices_other,
                ),
                title: Text(
                  d.current ? tr('{p0} (máy này)', {'p0': d.name}) : d.name,
                ),
                subtitle: Text(
                  tr('Hoạt động lần cuối: {p0}', {
                    'p0': formatDateTime(d.lastSeen),
                  }),
                ),
                trailing: d.current
                    ? null
                    : IconButton(
                        tooltip: tr('Gỡ thiết bị'),
                        icon: const Icon(Icons.link_off),
                        onPressed: () => _revoke(d),
                      ),
              ),
          ],
        );
      },
    ),
  );
}
