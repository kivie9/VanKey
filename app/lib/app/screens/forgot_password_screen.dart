/// Quên mật khẩu: chọn cách đặt lại trên máy còn kho, khôi phục bằng recovery key, và cài đặt hai cách đó.
library;

import 'package:material_ui/material_ui.dart';

import '../widgets/forgot_help_link.dart';
import '../widgets/secret_field.dart';
import '../constants.dart';
import '../format.dart';
import '../i18n.dart';
import '../theme.dart';
import '../vault_controller.dart';
import '../widgets/common.dart';
import '../widgets/form_layout.dart';
import '../widgets/reauth.dart';
import '../widgets/recovery_actions.dart';
import '../widgets/recovery_key_box.dart';
import '../widgets/ui.dart';
import 'cloudflare_screens.dart';

/// Trang nhập mật khẩu mới hai lần. Trả mật khẩu qua `Navigator.pop`.
class NewPasswordPage extends StatefulWidget {
  const NewPasswordPage({super.key});

  @override
  State<NewPasswordPage> createState() => _NewPasswordPageState();
}

class _NewPasswordPageState extends State<NewPasswordPage> {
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
    final ok = AccountPolicy.checkNewPassword(_a.text) == null && _a.text == _b.text;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Đặt mật khẩu mới'))),
      body: ListView(
        padding: formPadding(MediaQuery.sizeOf(context).width),
        children: [
          _secretField(_a, tr('Mật khẩu mới (từ {p0} ký tự)', {'p0': AccountPolicy.minPasswordLength}), () => setState(() {})),
          NewPasswordHint(_a.text),
          const SizedBox(height: Gap.lg),
          _secretField(_b, tr('Nhập lại mật khẩu mới'), () => setState(() {})),
        ],
      ),
      bottomNavigationBar: FormBar(
        padding: const EdgeInsets.all(Gap.lg),
        child: FilledButton(onPressed: ok ? () => Navigator.pop(context, _a.text) : null, child: Text(tr('Đặt'))),
      ),
    );
  }
}

Widget _secretField(TextEditingController c, String label, VoidCallback onChanged) =>
    SecretField(controller: c, onChanged: (_) => onChanged(), decoration: InputDecoration(labelText: label));

Future<String?> _askNewPassword(BuildContext context) => Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const NewPasswordPage()));

Widget _busyLabel(bool busy, String label) => busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(label);

/// Kho đang mở và người dùng quên mật khẩu hiện tại.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late Future<(ResetOption, bool?)> _state = _load();
  bool _busy = false;

  VaultController get _c => widget.controller;

  Future<(ResetOption, bool?)> _load() async {
    final option = await _c.resetOption();
    // Mất phiên thì không hỏi được trạng thái: vẫn cho thử, máy chủ quyết định.
    final recovery = _c.signedInToServer && option is! ResetBlocked ? (await _c.accountRecoveryStatus()).enabled : null;
    return (option, recovery);
  }

  void _reload() {
    if (mounted) setState(() => _state = _load());
  }

  /// Chạy một thao tác, hiện lỗi hoặc [done], rồi đọc lại trạng thái.
  Future<bool> _run(Future<String?> Function() op, {String? done}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final error = await op();
    final message = error ?? done;
    if (message != null) messenger.showMessage(message);
    if (mounted) setState(() => _busy = false);
    _reload();
    return error == null;
  }

  Future<void> _resetNow() async {
    if (!await ensureVerified(context, _c, always: true) || !mounted) return;
    final password = await _askNewPassword(context);
    if (password == null || !mounted) return;
    await _run(() => _c.setPassword(password), done: tr('Đã đặt mật khẩu mới'));
  }

  Future<void> _request() async {
    if (!await ensureVerified(context, _c, always: true) || !mounted) return;
    // Hết thời gian chờ, thiết bị phải mở lại được kho.
    if (!await _c.enableBiometricFromSession() && _c.lockAfterSeconds != LockPolicy.never) {
      if (!mounted) return;
      final go = await confirmDialog(
        context,
        title: tr('Máy này không bật được mở khóa bằng sinh trắc'),
        message: tr('Sau thời gian chờ, bạn phải mở lại được kho trên máy này. Hãy chắc rằng bạn còn recovery key, hoặc chọn Không tự khóa trong Cài đặt trước khi đóng app. Nếu không, hãy hủy.'),
        confirmLabel: tr('Vẫn gửi yêu cầu'),
      );
      if (!go) return;
    }
    if (!mounted) return;
    await _run(_c.requestPasswordReset);
  }

  Future<void> _complete() async {
    if (!await ensureVerified(context, _c, always: true) || !mounted) return;
    final password = await _askNewPassword(context);
    if (password == null || !mounted) return;
    await _run(() => _c.completePasswordReset(password), done: tr('Đã đặt mật khẩu mới'));
  }

  Future<void> _cancel({required bool own}) async {
    if (own) {
      await _run(() => _c.cancelPasswordReset(), done: tr('Đã hủy yêu cầu đặt lại'));
      return;
    }
    final secrets = await askSecrets(context, title: tr('Hủy yêu cầu đặt lại'), labels: [tr('Mật khẩu kho')], confirmLabel: tr('Hủy yêu cầu'));
    if (secrets == null || !mounted) return;
    await _run(() => _c.cancelPasswordReset(password: secrets.single), done: tr('Đã hủy yêu cầu đặt lại'));
  }

  Future<void> _useRecoveryKey() async {
    await pushPage(context, RecoverAccountScreen(controller: _c, url: _c.cfSession?.baseUrl ?? _c.serverUrl, username: _c.accountName));
    _reload();
  }

  Widget _card(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(bottom: Gap.lg),
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: Gap.sm),
              ...children,
            ],
          ),
        ),
      );

  Widget _action(String label, VoidCallback onPressed, {bool primary = true}) => Padding(
        padding: const EdgeInsets.only(top: Gap.md),
        child: primary
            ? FilledButton(onPressed: _busy ? null : onPressed, child: _busyLabel(_busy, label))
            : OutlinedButton(onPressed: _busy ? null : onPressed, child: Text(label, textAlign: TextAlign.center)),
      );

  List<Widget> _waitCard(ResetPending? pending) {
    if (pending == null) {
      return [
        Text(tr('Gửi yêu cầu rồi chờ 48 giờ, sau đó đặt mật khẩu mới ngay trên máy này. Tài khoản và dữ liệu giữ nguyên, không cần mật khẩu cũ hay recovery key. Trong lúc chờ, ai biết mật khẩu cũ đều hủy được.')),
        _action(tr('Gửi yêu cầu đặt lại'), _request),
      ];
    }
    if (!pending.own) {
      return [
        Notice(
          tr('Thiết bị "{p0}" đã yêu cầu đặt lại mật khẩu, hiệu lực từ {p1}. Nếu không phải bạn, hãy hủy hoặc gỡ thiết bị đó.', {'p0': pending.deviceName, 'p1': formatDateTime(pending.readyAt)}),
          tone: NoticeTone.warn,
          icon: Icons.warning_amber_rounded,
        ),
        _action(tr('Hủy yêu cầu'), () => _cancel(own: false)),
        _action(tr('Xem thiết bị đã đăng nhập'), () => pushPage(context, CloudflareDevicesScreen(controller: _c)).then((_) => _reload()), primary: false),
      ];
    }
    final ready = pending.readyBy(DateTime.now());
    return [
      Text(
        ready
            ? tr('Đã hết thời gian chờ. Đặt mật khẩu mới trước {p0}.', {'p0': formatDateTime(pending.expiresAt)})
            : tr('Đã gửi yêu cầu. Đặt được mật khẩu mới từ {p0}. Đừng đăng xuất, xóa dữ liệu app, đổi vân tay hay PIN của máy.', {'p0': formatDateTime(pending.readyAt)}),
      ),
      if (ready) _action(tr('Đặt mật khẩu mới'), _complete),
      _action(tr('Hủy yêu cầu'), () => _cancel(own: true), primary: false),
    ];
  }

  String _blockedText(ResetBlock reason) => switch (reason) {
        ResetBlock.sessionRejected => tr('Máy chủ không còn chấp nhận phiên đăng nhập này nên không đặt lại từ máy này được.'),
        ResetBlock.offline => tr('Không kết nối được máy chủ. Thử lại khi có mạng.'),
        ResetBlock.serverOld => tr('Máy chủ chưa hỗ trợ chức năng này, cần cập nhật máy chủ.'),
        ResetBlock.turnedOff => tr('Tài khoản đã tắt đặt lại mật khẩu từ thiết bị.'),
        ResetBlock.notRegistered => tr('Chưa dùng được: tài khoản chưa đăng ký cách này khi bạn còn nhập mật khẩu.'),
      };

  /// Đường còn lại khi không đặt lại được tài khoản.
  Widget _migrationGuide({required bool expanded}) => Card(
        child: ExpansionTile(
          initiallyExpanded: expanded,
          title: Text(tr('Chuyển dữ liệu sang tài khoản mới')),
          childrenPadding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('1. Nếu không còn recovery key: tạo mã mới trong Cài đặt → Tài khoản và lưu lại.\n2. Cài đặt → Dữ liệu → Xuất và sao lưu → Sao lưu mã hóa (.vkv).\n3. Tạo tài khoản mới (tên khác) hoặc kho mới.\n4. Cài đặt → Dữ liệu → Nhập dữ liệu, mở file bằng recovery key.\n5. Kiểm tra đủ mục và mã 2FA, đồng bộ, rồi mới xóa kho cũ.\n\nMục trong thùng rác và lịch sử mở khóa không đi theo file. Đừng đăng xuất kho cũ trước khi xong.')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Quên mật khẩu hiện tại'))),
        body: FutureBuilder<(ResetOption, bool?)>(
          future: _state,
          builder: (context, snap) {
            final value = snap.data;
            if (value == null || snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final (option, recovery) = value;
            final blocked = option is ResetBlocked;
            return ListView(
              padding: formPadding(MediaQuery.sizeOf(context).width),
              children: switch (option) {
                ResetNow() => [
                    _card(tr('Đặt mật khẩu mới'), [
                      Text(tr('Kho này không dùng tài khoản máy chủ nên đặt được mật khẩu mới ngay. Bạn cần xác thực lại trước.')),
                      _action(tr('Đặt mật khẩu mới'), _resetNow),
                    ]),
                    const ForgotHelpLink(),
                  ],
                _ => [
                    _card(tr('Dùng recovery key (hiệu lực ngay)'), [
                      if (recovery == false)
                        Text(tr('Tài khoản chưa bật khôi phục bằng recovery key, nên cách này không dùng được.'))
                      else ...[
                        Text(tr('Cần recovery key đã lưu và mạng. Chỉ dùng được khi tài khoản đã bật khôi phục bằng recovery key.')),
                        _action(tr('Nhập recovery key'), _useRecoveryKey),
                      ],
                    ]),
                    _card(tr('Đặt lại từ máy này (chờ 48 giờ)'), [
                      if (option is ResetAfterWait) ..._waitCard(option.pending),
                      if (option is ResetBlocked) ...[
                        Text(_blockedText(option.reason)),
                        if (option.reason == ResetBlock.offline) _action(tr('Thử lại'), _reload, primary: false),
                      ],
                    ]),
                    _migrationGuide(expanded: blocked && recovery == false),
                    const ForgotHelpLink(),
                  ],
              },
            );
          },
        ),
      );
}

/// Khôi phục tài khoản bằng tên đăng nhập và recovery key. Dùng cho máy mới và cho máy còn kho.
class RecoverAccountScreen extends StatefulWidget {
  const RecoverAccountScreen({super.key, required this.controller, required this.url, this.username});
  final VaultController controller;
  final String url;
  final String? username;

  @override
  State<RecoverAccountScreen> createState() => _RecoverAccountScreenState();
}

class _RecoverAccountScreenState extends State<RecoverAccountScreen> {
  late final _user = TextEditingController(text: widget.username ?? '');
  final _key = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  RecoveryAttempt? _attempt;
  RecoveryPlan? _plan;
  bool _saved = false;
  bool _busy = false;
  String? _error;

  VaultController get _c => widget.controller;

  @override
  void dispose() {
    for (final t in [_user, _key, _pass, _confirm]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _guard(Future<String?> Function() step) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await step();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _begin() => _guard(() async {
        final r = await _c.beginAccountRecovery(url: widget.url, username: _user.text, recoveryText: _key.text);
        _attempt = r.attempt;
        return r.error;
      });

  Future<void> _prepare() => _guard(() async {
        final r = await _c.prepareAccountRecovery(_attempt!, _pass.text);
        _plan = r.plan;
        return r.error;
      });

  Future<void> _finish() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await _guard(() async {
      final error = await _c.completeAccountRecovery(_plan!);
      if (error == null) {
        navigator.popUntil((r) => r.isFirst);
        messenger.showMessage(tr('Đã đặt mật khẩu mới. Các thiết bị khác phải đăng nhập lại.'));
      }
      return error;
    });
  }

  List<Widget> _keyStep() => [
        Text(tr('Nhập tên đăng nhập và recovery key đã lưu. Chỉ dùng được khi tài khoản đã bật khôi phục bằng recovery key.')),
        const SizedBox(height: Gap.sm),
        Text(tr('Máy chủ: {p0}', {'p0': widget.url}), style: TextStyle(color: AppColors.of(context).muted)),
        const SizedBox(height: Gap.lg),
        TextField(
          controller: _user,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: tr('Tên đăng nhập')),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Gap.md),
        TextField(
          controller: _key,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(labelText: tr('Mã khôi phục')),
          onChanged: (_) => setState(() {}),
        ),
      ];

  List<Widget> _passwordStep() => [
        Text(tr('Recovery key đúng. Đặt mật khẩu mới cho tài khoản và kho.')),
        const SizedBox(height: Gap.lg),
        _secretField(_pass, tr('Mật khẩu mới (từ {p0} ký tự)', {'p0': AccountPolicy.minPasswordLength}), () => setState(() {})),
        NewPasswordHint(_pass.text),
        const SizedBox(height: Gap.md),
        _secretField(_confirm, tr('Nhập lại mật khẩu mới'), () => setState(() {})),
      ];

  List<Widget> _newKeyStep() => [
        Text(tr('Đây là recovery key mới, thay cho mã bạn vừa nhập. Lưu nó trước khi tiếp tục. Chưa có gì được gửi đi.')),
        const SizedBox(height: Gap.lg),
        RecoveryKeyBox(_plan!.recoveryKey),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _saved,
          onChanged: _busy ? null : (v) => setState(() => _saved = v ?? false),
          title: Text(tr('Tôi đã lưu mã khôi phục ở nơi an toàn')),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final (List<Widget> body, String label, VoidCallback? next) = _plan != null
        ? (_newKeyStep(), tr('Đổi mật khẩu'), _saved ? _finish : null)
        : _attempt != null
            ? (
                _passwordStep(),
                tr('Tiếp tục'),
                AccountPolicy.checkNewPassword(_pass.text) == null && _pass.text == _confirm.text ? _prepare : null,
              )
            : (_keyStep(), tr('Tiếp tục'), _user.text.trim().isNotEmpty && _key.text.trim().isNotEmpty ? _begin : null);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Khôi phục tài khoản'))),
      body: ListView(
        padding: formPadding(MediaQuery.sizeOf(context).width),
        children: [
          ...body,
          if (_attempt == null) const Padding(padding: EdgeInsets.only(top: Gap.md), child: ForgotHelpLink()),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(top: Gap.md), child: Notice(_error!, tone: NoticeTone.error, icon: Icons.error_outline)),
        ],
      ),
      bottomNavigationBar: FormBar(
        padding: const EdgeInsets.all(Gap.lg),
        child: FilledButton(onPressed: _busy ? null : next, child: _busyLabel(_busy, label)),
      ),
    );
  }
}

/// Bật, tắt hai cách lấy lại tài khoản máy chủ.
class RecoverySettingsScreen extends StatefulWidget {
  const RecoverySettingsScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  State<RecoverySettingsScreen> createState() => _RecoverySettingsScreenState();
}

class _RecoverySettingsScreenState extends State<RecoverySettingsScreen> {
  late Future<({bool? recovery, ResetOption reset, String? error})> _state = _load();
  bool _busy = false;

  VaultController get _c => widget.controller;

  Future<({bool? recovery, ResetOption reset, String? error})> _load() async {
    final r = await _c.accountRecoveryStatus();
    return (recovery: r.enabled, reset: await _c.resetOption(), error: r.error);
  }

  Future<void> _run(Future<void> Function() op) async {
    setState(() => _busy = true);
    await op();
    if (mounted) {
      setState(() {
        _busy = false;
        _state = _load();
      });
    }
  }

  Future<void> _toggleRecovery(bool on) => _run(() async {
        final messenger = ScaffoldMessenger.of(context);
        if (!on) {
          final s = await askSecrets(context, title: tr('Tắt khôi phục bằng recovery key'), labels: [tr('Mật khẩu kho')], hint: tr('Sau khi tắt, quên mật khẩu thì không khôi phục tài khoản bằng recovery key được.'));
          if (s == null) return;
          final error = await _c.disableAccountRecovery(s.single);
          messenger.showMessage(error ?? tr('Đã tắt'));
          return;
        }
        final useCurrent = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Bật khôi phục bằng recovery key')),
            scrollable: true,
            content: Text(tr('Bật: nếu quên mật khẩu, tên đăng nhập và recovery key đủ để đặt mật khẩu mới từ bất kỳ thiết bị nào. Người có cả hai thông tin này chiếm được tài khoản và đọc được kho.')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Hủy'))),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Tạo mã mới'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Dùng mã đang có'))),
            ],
          ),
        );
        if (useCurrent == null || !mounted) return;
        if (!useCurrent) {
          await rotateRecoveryKey(context, _c);
          return;
        }
        final s = await askSecrets(context, title: tr('Bật khôi phục bằng recovery key'), labels: [tr('Mật khẩu kho'), tr('Mã khôi phục')]);
        if (s == null) return;
        final error = await _c.enableAccountRecoveryWithKey(s[0], s[1]);
        messenger.showMessage(error ?? tr('Đã bật'));
      });

  Future<void> _toggleReset(bool on) => _run(() async {
        final messenger = ScaffoldMessenger.of(context);
        final s = await askSecrets(context, title: on ? tr('Bật đặt lại từ thiết bị') : tr('Tắt đặt lại từ thiết bị'), labels: [tr('Mật khẩu kho')]);
        if (s == null) return;
        final error = await _c.setVaultResetEnabled(on, s.single);
        messenger.showMessage(error ?? (on ? tr('Đã bật') : tr('Đã tắt')));
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Khi quên mật khẩu'))),
        body: FutureBuilder<({bool? recovery, ResetOption reset, String? error})>(
          future: _state,
          builder: (context, snap) {
            final v = snap.data;
            if (v == null || snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final reset = v.reset;
            // `null`: không biết trạng thái.
            final bool? resetOn = switch (reset) {
              ResetAfterWait() => true,
              ResetBlocked(reason: ResetBlock.turnedOff || ResetBlock.notRegistered) => false,
              _ => null,
            };
            return ListView(
              padding: formPadding(MediaQuery.sizeOf(context).width),
              children: [
                if (v.error != null) Padding(padding: const EdgeInsets.only(bottom: Gap.md), child: Notice(v.error!, tone: NoticeTone.warn)),
                SwitchListTile(
                  title: Text(tr('Khôi phục bằng recovery key')),
                  subtitle: Text(tr('Tên đăng nhập và recovery key đặt được mật khẩu mới ngay, từ bất kỳ thiết bị nào. Mặc định tắt.')),
                  value: v.recovery == true,
                  onChanged: _busy || v.recovery == null ? null : _toggleRecovery,
                ),
                SwitchListTile(
                  title: Text(tr('Đặt lại mật khẩu từ thiết bị này')),
                  subtitle: Text(tr('Thiết bị đã đăng nhập và mở được kho đặt được mật khẩu mới sau 48 giờ chờ. Ai biết mật khẩu cũ hủy được yêu cầu.')),
                  value: resetOn == true,
                  onChanged: _busy || resetOn == null ? null : _toggleReset,
                ),
                ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: Text(tr('Quên mật khẩu hiện tại')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushPage(context, ForgotPasswordScreen(controller: _c)),
                ),
                const ForgotHelpLink(),
              ],
            );
          },
        ),
      );
}

/// Vừa mở bằng recovery key: hỏi có đặt mật khẩu mới không. Không bắt buộc, vì kiểm tra mã định kỳ cũng mở bằng mã.
Future<void> offerNewPasswordAfterRecovery(BuildContext context, VaultController controller) async {
  if (!controller.takeRecoveryUnlockPrompt()) return;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Đặt mật khẩu mới?')),
      content: Text(tr('Bạn vừa mở kho bằng mã khôi phục. Nếu đã quên mật khẩu, hãy đặt mật khẩu mới.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Để sau'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Đặt mật khẩu mới'))),
      ],
    ),
  );
  if (go == true && context.mounted) await pushPage(context, ForgotPasswordScreen(controller: controller));
}
