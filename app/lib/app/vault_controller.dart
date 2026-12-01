import 'demo_data.dart';
import 'conflict_store.dart';
import 'constants.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto/csprng.dart';
import '../core/crypto/kdf.dart';
import '../core/crypto/keyslot.dart' show KeySlotType;
import '../core/crypto/recovery_key.dart';
import '../core/sync/account_api.dart';
import '../core/errors.dart';
import '../core/sync/cloudflare_sync.dart';
import '../core/sync/folder_sync_provider.dart';
import '../core/sync/record_sync.dart';
import '../core/sync/sync_provider.dart';
import '../core/sync/sync_service.dart';
import '../core/sync/sync_state_file.dart';
import '../core/sync/drive_sync.dart';
import '../core/vault/merge.dart';
import 'google_drive_auth.dart';
import '../core/vault/hlc.dart';
import '../core/vault/models.dart';
import '../core/vault/vault_session.dart';
import '../core/vault/vault_file.dart' show VaultHeader;
import '../core/vault/slots_mac.dart';
import '../core/vault/unlock_log.dart';
import '../core/sync/unlock_remote.dart';
import 'app_settings.dart';
import 'secure_prefs.dart';
import 'server_config.dart';
import 'sync_target.dart';
import 'unlock_guard.dart';
import 'unlock_history_store.dart';
import '../core/vault/vault_storage.dart';
import 'notification_service.dart';
import 'brand.dart';
import 'widgets/tag_badge.dart' show TagPalette;
import 'isolate_ops.dart';
import 'platform_bridge.dart';
import './i18n.dart';
import 'error_text.dart';

export '../core/sync/account_api.dart' show ResetPending;
export 'app_settings.dart' show GroupBy, SortBy;

part 'vault_unlock_history.dart';
part 'vault_biometric.dart';
part 'vault_recovery.dart';
part 'vault_cloudflare.dart';
part 'vault_reconnect.dart';
part 'vault_drive.dart';
part 'vault_sync.dart';
part 'vault_editing.dart';

enum Phase { loading, onboarding, locked, unlocked }

enum SyncStatus { off, idle, syncing, error }

/// Giữ kho trong bộ nhớ, mở/khóa, và tự lưu sau mỗi thay đổi (gộp trong ~500 ms).
///
/// Argon2id (~1 giây) luôn chạy trong isolate riêng để giao diện không đứng.
class VaultController extends ChangeNotifier {
  Phase phase = Phase.loading;
  VaultData data = const VaultData();
  bool busy = false;

  /// Lỗi hiển thị cho người dùng (đã dịch), hoặc `null`.
  String? error;

  /// Recovery key vừa tạo, giữ lại cho tới khi người dùng xác nhận đã lưu.
  String? pendingRecovery;

  /// Cài đặt trên máy này (file `settings.json`). Đổi qua các hàm `set...` để được lưu và báo giao diện.
  AppSettings _settings = AppSettings();

  int get lockAfterSeconds => _settings.lockAfterSeconds;
  String get themeMode => _settings.themeMode;
  String get language => _settings.language;
  int get accent => _settings.accent;
  bool get blockScreenshots => _settings.blockScreenshots;
  bool get showLogos => _settings.showLogos;
  Map<String, int> get tagColors => _settings.tagColors;
  List<String> get extraTags => _settings.extraTags;
  Map<String, DateTime> get snoozed => _settings.snoozed;
  GroupBy get groupBy => _settings.groupBy;
  set groupBy(GroupBy v) => _settings.groupBy = v;
  SortBy get sortBy => _settings.sortBy;
  set sortBy(SortBy v) => _settings.sortBy = v;
  ItemType get lastType => _settings.lastType;
  set lastType(ItemType v) => _settings.lastType = v;

  SyncTarget? get _syncTarget => SyncTarget.fromJson(_settings.sync);
  set _syncTarget(SyncTarget? v) => _settings.sync = v?.toJson();

  /// Đếm lần nhập sai (chờ lâu dần) và giữ tạm các lần nhập sai cho lịch sử mở khóa.
  final UnlockGuard _guard = UnlockGuard();
  bool biometricEnabled = false;

  /// Vân tay vừa bị tắt vì bản cũ cất mật khẩu không an toàn: nhắc người dùng bật lại (Cài đặt > Tài khoản).
  bool bioNeedsReenable = false;
  static const _bioKey = 'vault.bio.passphrase'; // bản cũ (Android, Windows) / iOS, macOS: mật khẩu kho
  static const _bioBlobKey = 'vault.bio.key.v1'; // Android, Windows: vault key đã mã hóa bằng khóa cần sinh trắc
  LocalAuthentication _localAuth = LocalAuthentication();

  @visibleForTesting
  set debugLocalAuth(LocalAuthentication value) => _localAuth = value;
  DateTime? _pausedAt;
  bool _external = false;

  /// Chỉ còn cho kho cũ đã tạo ở chế độ "không mật khẩu" (khóa nằm trong Android Keystore, app tự mở).
  /// App không còn cho tạo hay chuyển sang chế độ này; kho cũ vẫn mở được và nên đặt mật khẩu trong Cài đặt.
  bool noPassword = false;

  static const _secure = SecurePrefs();
  static const _secretKey = 'vault.device.secret';

  // ---- Lịch sử mở khóa ----

  /// Id của máy này (cùng id dùng cho đồng bộ).
  String deviceId = '';

  /// `null` khi chưa [init] (test giao diện).
  UnlockHistoryStore? _unlockStore;
  List<UnlockEvent>? _debugUnlockEvents;

  /// Lịch sử mở khóa đang biết, mới nhất trước.
  List<UnlockEvent> get unlockEvents => _debugUnlockEvents ?? _unlockStore?.events ?? const [];

  @visibleForTesting
  set debugUnlockEvents(List<UnlockEvent> events) => _debugUnlockEvents = events;

  /// Số lần nhập sai trước lần mở khóa vừa rồi, chờ giao diện báo cho người dùng.
  int _failedBeforeUnlock = 0;

  /// Chế độ "Không tự khóa": vault key (32 byte, base64) cất trong Android Keystore để mở app là vào thẳng, không chạy
  /// lại Argon2id. Chỉ hỏi mật khẩu lại sau khi người dùng tự khóa, đổi sang chế độ tự khóa khác, hoặc xóa kho.
  static const _rememberKey = 'vault.remember.key';
  static const _legacyRememberKey = 'vault.remember.passphrase'; // bản trước cất mật khẩu: đổi sang cất khóa ở lần mở đầu

  // ---- Đồng bộ ----
  SyncBackend? provider;
  SyncStatus syncStatus = SyncStatus.off;
  String? syncError;
  DateTime? lastSync;
  List<ItemConflict> conflicts = [];

  /// Khe khóa trên máy chủ khác máy này và không xác thực được (xem [VaultSync.repairServerKeys]).
  bool serverKeysUntrusted = false;

  /// Yêu cầu đặt lại mật khẩu đang chờ của tài khoản (xem [VaultRecovery]).
  ResetPending? resetPending;

  /// Lần tự đăng ký đặt lại từ thiết bị này đang chạy, nếu có.
  Future<void>? _resetRegistration;

  @visibleForTesting
  Future<void> get debugResetRegistration => _resetRegistration ?? Future<void>.value();

  /// Máy chủ báo mật khẩu mở kho không phải mật khẩu tài khoản: không thử lại, tránh làm khóa đăng nhập.
  bool _resetRegistrationRefused = false;

  bool _recoveryUnlockPrompt = false;

  /// `true` đúng một lần sau khi mở kho bằng mã khôi phục: giao diện hỏi có đặt mật khẩu mới không.
  bool takeRecoveryUnlockPrompt() {
    final due = _recoveryUnlockPrompt && phase == Phase.unlocked && !noPassword && !sessionRejected;
    if (due) _recoveryUnlockPrompt = false;
    return due;
  }

  /// Đã bật khôi phục bằng recovery key khi tạo tài khoản nhưng máy chủ chưa nhận.
  bool recoverySetupFailed = false;
  SyncState _syncState = const SyncState();
  late final CloudflareApi _cfApi = CloudflareApi(
    fallbacks: const {ServerPolicy.defaultUrl: ServerPolicy.backupUrl},
    extraHeaders: headersFor,
  );
  CloudflareSession? cfSession;
  static const _cfKey = 'cloudflare.session';
  Timer? _syncTimer;

  // ---- Máy chủ đã chọn ----
  final ServerConfig _server = ServerConfig();

  /// Địa chỉ máy chủ tự dựng đã cấu hình; null = dùng máy chủ VanKey.
  String? get customServerUrl => _server.customUrl;

  /// Mã mời của máy chủ tự dựng (chỉ gửi khi tạo tài khoản).
  String get serverInviteCode => _server.inviteCode;

  /// Tham số tùy chỉnh của máy chủ tự dựng, gửi dưới dạng HTTP header.
  Map<String, String> get serverHeaders => _server.headers;

  /// Header gửi kèm yêu cầu tới [baseUrl]: chỉ cho đúng máy chủ tự dựng đã cấu hình.
  Map<String, String> headersFor(String baseUrl) => _server.headersFor(baseUrl);

  bool get isSelfHost => _server.isSelfHost;
  String get serverUrl => _server.url;

  /// Tên ngắn để hiện trên giao diện.
  String get serverName => _server.name;

  /// Đang gắn với một tài khoản máy chủ (kể cả khi phiên cần đăng nhập lại).
  bool get signedInToServer => cfSession != null || _syncTarget is ServerTarget;

  /// Tên đăng nhập máy chủ, kể cả khi phiên cần đăng nhập lại; null = không gắn với tài khoản nào.
  String? get accountName {
    final s = cfSession;
    if (s != null) return s.username;
    final t = _syncTarget;
    return t is ServerTarget ? t.username : null;
  }

  /// Máy chủ không còn chấp nhận phiên này: phiên hết hạn, thiết bị bị gỡ hoặc tài khoản không còn (máy chủ không cho
  /// phân biệt). App không tự làm gì với kho; người dùng chọn cách xử lý.
  bool get sessionRejected => _settings.sessionRejected && _syncTarget is ServerTarget;

  bool _rejectionPrompted = false;

  /// `true` đúng một lần cho mỗi lần phát hiện (mỗi lần chạy app): giao diện tự mở hộp thoại lựa chọn.
  bool takeSessionRejectedPrompt() {
    if (_rejectionPrompted || !sessionRejected || phase != Phase.unlocked) return false;
    return _rejectionPrompted = true;
  }

  Future<void> _setSessionRejected(bool value) async {
    if (_settings.sessionRejected == value) return;
    if (!value) _rejectionPrompted = false;
    await _updateSettings(() => _settings.sessionRejected = value);
  }

  /// Lưu lựa chọn máy chủ. [selfHostUrl] null = máy chủ VanKey. Địa chỉ không hợp lệ thì không đổi gì.
  Future<void> setServer({
    String? selfHostUrl,
    String inviteCode = '',
    Map<String, String> headers = const {},
  }) async {
    if (!await _server.select(selfHostUrl: selfHostUrl, inviteCode: inviteCode, headers: headers)) return;
    await _updateSettings(() {});
  }

  /// Chỉ để test: thay đăng nhập Google thật và địa chỉ Drive bằng bản giả.
  @visibleForTesting
  DriveAccountAuth Function() driveAuthFactory = GoogleDriveAuth.new;
  @visibleForTesting
  Uri? driveBase;
  DriveAccountAuth? _driveAuth;
  DriveAccountAuth? _pendingDriveAuth; // đã đăng nhập Google nhưng chưa chọn tạo/mở kho (màn đầu tiên)
  late SyncStateFile _syncStateFile;
  late ConflictStore _conflictStore;

  late File _file;
  late File _settingsFile;
  late HlcClock clock;
  VaultSession? _session;
  Timer? _saveTimer;
  Future<void> _saving = Future.value();
  Future<void> _savingSettings = Future.value();

  /// [dir] chỉ để test: thư mục lưu thay cho thư mục của app.
  /// [onSettingsLoaded]: gọi ngay khi đọc xong cài đặt (giao diện, ngôn ngữ), trước các bước chậm hơn.
  Future<void> init({Directory? dir, VoidCallback? onSettingsLoaded}) async {
    dir ??= await getApplicationSupportDirectory();
    _file = File('${dir.path}${Platform.pathSeparator}vankey.vkv');
    final idFile = File('${dir.path}${Platform.pathSeparator}device.id');
    String id;
    if (await idFile.exists()) {
      id = (await idFile.readAsString()).trim();
    } else {
      id = uuidV4().replaceAll('-', '');
      await idFile.writeAsString(id, flush: true);
    }
    _settingsFile = File(
      '${dir.path}${Platform.pathSeparator}${Storage.settingsFile}',
    );
    try {
      if (await _settingsFile.exists()) _settings = AppSettings.decode(await _settingsFile.readAsString());
    } on Object {
      // Không đọc được file thì dùng mặc định.
    }
    final su = _settings.serverUrl;
    if (su != null) {
      _server.customUrl = ServerConfig.customUrlFrom(su);
    } else if (_syncTarget case ServerTarget(url: final old?)) {
      // Bản trước chưa lưu lựa chọn máy chủ: lấy theo tài khoản đang đăng nhập.
      _server.customUrl = ServerConfig.customUrlFrom(old);
    }
    BrandConfig.enabled = showLogos;
    notifyListeners();
    onSettingsLoaded?.call();
    await _server.loadSecrets();
    _syncStateFile = SyncStateFile(File('${dir.path}${Platform.pathSeparator}sync_state.json'));
    _conflictStore = ConflictStore(File('${dir.path}${Platform.pathSeparator}conflicts.bin'));
    _applySyncConfig();
    await _restoreCloudflare();
    await _loadSyncState();
    await PlatformBridge.setSecure(on: blockScreenshots);
    await _dropLegacyBio();
    await _guard.load();
    biometricEnabled = (await _readBio()) != null;
    clock = HlcClock(node: id);
    deviceId = id;
    _unlockStore = UnlockHistoryStore(File('${dir.path}${Platform.pathSeparator}unlock_history.bin'));
    if (!await _file.exists()) {
      phase = Phase.onboarding;
      notifyListeners();
      return;
    }
    final secret = await _readSecret();
    if (secret != null) {
      final ok = await _unlock(
        (b) => isoOpenPassphrase(b, secret),
        method: UnlockMethod.remembered,
        trackFailures: false,
      );
      if (ok) {
        noPassword = true;
        notifyListeners();
        return;
      }
      await _deleteSecret(); // bí mật cũ không còn khớp: quay về nhập mật khẩu
    }
    if (lockAfterSeconds == LockPolicy.never && await _openRemembered()) return;
    phase = Phase.locked;
    error = null;
    notifyListeners();
  }

  Future<String?> _readSecret() => _secure.read(_secretKey);

  Future<void> _deleteSecret() => _secure.delete(_secretKey);

  Future<String?> _readStored(String key) => _secure.read(key);

  /// Mở kho bằng khóa đã ghi nhớ. Khóa không còn khớp (kho đã xoay khóa ở máy khác) thì bỏ và hỏi mật khẩu.
  Future<bool> _openRemembered() async {
    final stored = await _readStored(_rememberKey);
    if (stored != null) {
      Uint8List? key;
      try {
        key = base64Decode(stored);
      } on FormatException {
        key = null;
      }
      final k = key;
      if (k != null &&
          await _unlock((b) => isoOpenKey(b, k), method: UnlockMethod.remembered, trackFailures: false)) {
        k.fillRange(0, k.length, 0);
        return true;
      }
      await _forget();
      return false;
    }
    // Bản trước cất mật khẩu: mở bằng mật khẩu đó một lần (chậm), rồi đổi sang cất khóa.
    final legacy = await _readStored(_legacyRememberKey);
    if (legacy == null) return false;
    final ok = await _unlock(
      (b) => isoOpenPassphrase(b, legacy),
      method: UnlockMethod.remembered,
      trackFailures: false,
    );
    await _forget();
    if (ok) await _remember();
    return ok;
  }

  /// Ghi nhớ vault key của kho đang mở, chỉ khi đang ở chế độ "Không tự khóa".
  Future<void> _remember() async {
    final s = _session;
    if (lockAfterSeconds != LockPolicy.never || s == null || s.isClosed) return;
    final key = s.exportKey();
    try {
      // Không ghi được thì lần sau mở app sẽ hỏi mật khẩu như cũ.
      await _secure.write(_rememberKey, base64Encode(key));
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  Future<void> _forget() => _secure.deleteAll([_rememberKey, _legacyRememberKey]);

  /// Lời báo (đã dịch) nếu [password] chưa đủ để làm mật khẩu mới, hoặc `null` nếu đạt. Xem [AccountPolicy.checkNewPassword].
  static String? newPasswordError(String password) =>
      AccountPolicy.newPasswordError(password);

  /// Chuyển sang chế độ có mật khẩu. Trả lời báo nếu mật khẩu chưa đủ mạnh (khi đó không đổi gì).
  Future<String?> setPassword(String passphrase) async {
    final weak = newPasswordError(passphrase);
    if (weak != null) return weak;
    final s = _session!;
    final updated = await isoRewrap(s, passphrase, Argon2Params.standard);
    s.close();
    _session = updated;
    await _afterPasswordChange();
    await _pushKeySlots();
    return null;
  }

  /// Phiên mang mật khẩu mới đã được nhận: ghi kho và bỏ mọi thứ gắn với mật khẩu cũ.
  Future<void> _afterPasswordChange() async {
    await _writeNow();
    await _deleteSecret();
    await disableBiometric();
    await _forget();
    await _remember();
    noPassword = false;
    await _noteChecked(PreventionPolicy.password);
    notifyListeners();
  }

  /// Đổi mật khẩu hay mã khôi phục thì khe khóa mới phải lên nơi đồng bộ ngay. Để tới lần sửa kế tiếp thì máy chủ đã
  /// nhận mật khẩu đăng nhập mới nhưng kho trên đó vẫn mở bằng mật khẩu cũ, và máy khác bị hỏi hai mật khẩu.
  /// Không đồng bộ được thì trạng thái đồng bộ báo lỗi và lần đồng bộ sau gửi tiếp.
  Future<void> _pushKeySlots() async {
    // Lần đang chạy dùng phiên cũ nên kết quả bị bỏ: chờ nó xong rồi mới đồng bộ lại.
    await _syncRun?.catchError((Object _) {});
    await syncNow();
  }

  Future<bool> verifyPassphrase(String passphrase) async {
    final bytes = await VaultStorage.read(_file);
    if (bytes == null) return false;
    try {
      final probe = await isoOpenPassphrase(bytes, passphrase);
      probe.close();
      return true;
    } on AuthenticationFailedException {
      return false;
    }
  }

  /// Đổi mật khẩu kho (phải nhập đúng mật khẩu hiện tại). Trả về lỗi để hiển thị, hoặc null nếu thành công.
  /// Đang đăng nhập máy chủ thì đổi luôn mật khẩu tài khoản trên máy chủ (một mật khẩu cho cả hai), TRƯỚC khi đổi
  /// trên máy: máy chủ không đổi được thì không đổi gì, tránh lệch mật khẩu giữa máy và máy chủ.
  Future<String?> changeVaultPassword(String current, String next) async {
    final weak = newPasswordError(next);
    if (weak != null) return weak;
    if (!await verifyPassphrase(current)) {
      return tr('Mật khẩu hiện tại không đúng');
    }
    final p = provider;
    final user = _serverUsername;
    if (p is CloudflareSync && user != null) {
      try {
        final fresh = await isoAuthKey(user, next);
        final server = p;
        await _withLegacyKey(user, current, (k) => server.changeAuthKey(k, fresh));
      } on CloudflareApiException catch (e) {
        // wrong_password: tài khoản cũ có mật khẩu tài khoản khác mật khẩu kho; khi đó chỉ đổi mật khẩu kho như trước.
        if (e.code != ApiErrorCode.wrongPassword) {
          return tr('Máy chủ chưa đổi được mật khẩu: {p0}', {'p0': errorText(e.message)});
        }
      } on SyncAuthException catch (e) {
        await _setSessionRejected(true);
        return tr('Máy chủ chưa đổi được mật khẩu: {p0}', {'p0': errorText(e.message)});
      } on SyncNetworkException catch (e) {
        return tr(
          'Không kết nối được máy chủ ({p0}). Mật khẩu chưa được đổi.',
          {'p0': errorText(e.message)},
        );
      }
    }
    final failed = await setPassword(next);
    if (failed == null) _registerResetKey(next);
    return failed;
  }

  /// Tên đăng nhập máy chủ đang dùng, nếu có.
  String? get _serverUsername {
    final fromSession = cfSession?.username ?? '';
    if (fromSession.isNotEmpty) return fromSession;
    final t = _syncTarget;
    return t is ServerTarget && t.username.isNotEmpty ? t.username : null;
  }

  /// Xóa hẳn tài khoản trên máy chủ (kho trên máy chủ, mọi thiết bị) rồi xóa kho trên máy này và về màn đầu.
  /// Cần nhập mật khẩu. Không hoàn tác được. Trả về lỗi để hiển thị, hoặc null nếu đã xóa.
  Future<String?> deleteServerAccount(String password) async {
    final p = provider;
    final user = _serverUsername;
    if (p is! CloudflareSync || user == null) {
      return tr('Chưa đăng nhập tài khoản máy chủ.');
    }
    try {
      final server = p;
      await _withLegacyKey(user, password, server.deleteAccount);
    } on CloudflareApiException catch (e) {
      return e.code == ApiErrorCode.wrongPassword ? tr('Mật khẩu không đúng') : errorText(e.message);
    } on SyncAuthException catch (e) {
      return errorText(e.message);
    } on SyncNetworkException catch (e) {
      return tr('Không kết nối được máy chủ ({p0}). Tài khoản chưa bị xóa.', {
        'p0': errorText(e.message),
      });
    }
    await _secure.delete(_cfKey);
    cfSession = null;
    await disableSync();
    await resetVault();
    return null;
  }

  /// Tạo mã khôi phục mới (mã cũ mất hiệu lực) và trả về để hiển thị một lần.
  Future<String> newRecoveryKey() async {
    final rec = await _session!.regenerateRecoveryKey();
    await _writeNow();
    await _noteChecked(PreventionPolicy.recovery);
    unawaited(_pushKeySlots()); // không bắt người dùng chờ mạng mới thấy mã
    return rec.formatted;
  }

  /// Xóa toàn bộ kho trên máy này và bắt đầu lại.
  Future<void> resetVault() async {
    _saveTimer?.cancel();
    _session?.close();
    _session = null;
    await _saving;
    for (final f in [
      _file,
      File('${_file.path}.bak'),
      File('${_file.path}.tmp'),
    ]) {
      if (await f.exists()) await f.delete();
    }
    await _deleteSecret();
    await disableBiometric();
    await _forget();
    await _guard.clearAll();
    await _conflictStore.delete();
    conflicts = [];
    serverKeysUntrusted = false;
    resetPending = null;
    recoverySetupFailed = false;
    _resetRegistrationRefused = false;
    _failedBeforeUnlock = 0;
    await _updateSettings(() => _settings.checks = {});
    await _unlockStore?.delete();
    data = const VaultData();
    noPassword = false;
    _verifiedAt = null;
    error = null;
    phase = Phase.onboarding;
    _scheduleNotifications(); // kho trống: bỏ các lịch nhắc của kho vừa xóa
    notifyListeners();
  }

  // ---- Tạo / mở / khóa ----

  Future<void> createVault(String passphrase) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      // Đo máy này để chọn tham số Argon2id vừa sức (nằm trong isolate nên không đứng giao diện).
      final (session, recovery) = await isoCreateCalibrated(passphrase);
      session.payload = const VaultData().toJson();
      _session = session;
      await _writeNow();
      await _remember();
      pendingRecovery = recovery.formatted;
    } catch (e) {
      error = tr('Không tạo được kho: {p0}', {'p0': e});
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Người dùng xác nhận đã lưu recovery key → vào app.
  void confirmRecoverySaved() {
    pendingRecovery = null;
    _markVerified();
    unawaited(_noteChecked(PreventionPolicy.password));
    unawaited(_noteChecked(PreventionPolicy.recovery));
    data = VaultData.fromJson(_session!.payload);
    phase = Phase.unlocked;
    notifyListeners();
    if (provider != null) {
      unawaited(syncNow()); // tài khoản máy chủ vừa tạo: đẩy kho lên ngay
    }
  }

  Future<bool> unlockWithPassphrase(String passphrase) async {
    final ok = await _unlock((bytes) => isoOpenPassphrase(bytes, passphrase), method: UnlockMethod.password);
    if (ok) _markVerified();
    if (ok) await _remember();
    // Không chờ: người gọi nhận kết quả ngay như trước, mốc được ghi xuống đĩa theo hàng đợi.
    if (ok) {
      unawaited(_noteChecked(PreventionPolicy.password));
      _registerResetKey(passphrase);
    }
    return ok;
  }

  Future<bool> unlockWithRecovery(String recoveryText) async {
    final RecoveryKey key;
    try {
      key = RecoveryKey.parse(recoveryText);
    } on VaultException {
      error = tr('Recovery key không đúng định dạng');
      notifyListeners();
      return false;
    }
    _recoveryUnlockPrompt = true; // đặt trước: màn chính dựng ngay khi kho mở
    final ok = await _unlock((bytes) => isoOpenRecovery(bytes, key), method: UnlockMethod.recovery);
    if (!ok) _recoveryUnlockPrompt = false;
    if (ok) _markVerified();
    if (ok) unawaited(_noteChecked(PreventionPolicy.recovery));
    return ok;
  }

  Future<bool> _unlock(
    Future<VaultSession> Function(Uint8List) open, {
    required String method,
    bool trackFailures = true,
  }) async {
    final blocked = trackFailures ? _guard.blockedMessage() : null;
    if (blocked != null) {
      error = blocked;
      notifyListeners();
      return false;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      final bytes = await VaultStorage.read(_file);
      if (bytes == null) {
        error = tr('Không thấy file kho');
        return false;
      }
      final session = await open(bytes);
      _session = session;
      final loaded = VaultData.fromJson(session.payload)..observeVersions(clock);
      data = loaded.purgeExpiredTrash(now: DateTime.now(), clock: clock);
      await _loadConflicts(session);
      phase = Phase.unlocked;
      unawaited(_startChecks());
      final logged = _logUnlock(method);
      _scheduleNotifications();
      await _guard.reset();
      await logged;
      // Đồng bộ sau khi file kho đã ghi xong, để không chạy chen giữa lúc mở khóa.
      unawaited(Future<void>.delayed(Duration.zero, syncNow));
      return true;
    } on AuthenticationFailedException {
      error = tr('Sai mật khẩu, hoặc file kho đã bị sửa');
      if (trackFailures) {
        error = await _guard.countFailure() ?? error;
        await _guard.rememberFailure(method);
      }
      return false;
    } on VaultException catch (e) {
      error = tr('Không mở được kho: {p0}', {'p0': errorText(e.message)});
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> lock() async {
    if (noPassword) return; // không có mật khẩu thì khóa cũng vô nghĩa
    await _forget(); // tự khóa thì lần mở sau phải nhập mật khẩu
    _saveTimer?.cancel();
    _syncTimer?.cancel();
    if (_session != null && phase == Phase.unlocked) {
      await _writeNow();
      await _conflictStore.flush();
      await _savingSettings;
    }
    _session?.close();
    _session = null;
    conflicts = []; // chứa mật khẩu: không giữ trong bộ nhớ khi kho đã khóa
    _recoveryUnlockPrompt = false;
    serverKeysUntrusted = false;
    resetPending = null;
    _unlockStore?.forget();
    _verifiedAt = null;
    data = const VaultData();
    phase = Phase.locked;
    error = null;
    notifyListeners();
  }

  // ---- Nhắc nhở ----

  Future<void> snooze(String key, int days) => _updateSettings(
    () => _settings.snoozed = {...snoozed, key: DateTime.now().add(Duration(days: days))},
  );

  Timer? _notifyTimer;

  void _scheduleNotifications() {
    _notifyTimer?.cancel();
    _notifyTimer = Timer(Timing.notifyDebounce, () async {
      try {
        await NotificationService.instance.reschedule(
          data.items.where((i) => !i.inTrash),
        );
      } on Object {
        // Không đặt được lịch thì thôi, không ảnh hưởng dữ liệu.
      }
    });
  }

  // ---- Xác thực lại trước thao tác nhạy cảm ----

  /// Lần gần nhất người dùng tự xác thực (mật khẩu, mã khôi phục hoặc sinh trắc). Mở kho bằng khóa đã ghi nhớ
  /// không tính.
  DateTime? _verifiedAt;

  void _markVerified() => _verifiedAt = DateTime.now();

  /// Còn trong thời gian không hỏi lại. Đồng hồ bị chỉnh lùi thì coi như hết hạn.
  bool get recentlyVerified {
    final at = _verifiedAt;
    if (at == null) return false;
    final age = DateTime.now().difference(at);
    return !age.isNegative && age.inSeconds < LockPolicy.reauthGraceSeconds;
  }

  /// Kho không mật khẩu và chưa bật sinh trắc thì không có gì để xác thực.
  bool get canReauthenticate => !noPassword || biometricEnabled;

  @visibleForTesting
  void debugExpireVerification() => _verifiedAt = null;

  /// Máy có hỏi được Windows Hello / vân tay không. Không cần bật "mở khóa bằng sinh trắc" trong app:
  /// xác thực lại chỉ cần hệ điều hành đã thiết lập sẵn.
  Future<bool> deviceAuthAvailable() async {
    if (biometricEnabled) return true;
    try {
      // Windows: "được hỗ trợ" nghĩa là Windows Hello đã thiết lập (mặt, vân tay hoặc PIN).
      if (Platform.isWindows) return await _localAuth.isDeviceSupported();
      return await _localAuth.canCheckBiometrics &&
          (await _localAuth.getAvailableBiometrics()).isNotEmpty;
    } on Object {
      return false;
    }
  }

  /// Hỏi Windows Hello / vân tay. `false` nếu máy chưa thiết lập, bị hủy hoặc lỗi.
  Future<bool> reauthWithBiometric() async {
    final stored = biometricEnabled ? await _readBio() : null;
    if (stored == null && !await deviceAuthAvailable()) return false;
    try {
      if (stored != null && _bioBound) {
        // Giải mã được nghĩa là hệ điều hành đã xác thực người dùng. Không dùng tới khóa nên xóa ngay.
        final blob = base64Decode(stored);
        final key = await external(
          () => PlatformBridge.bioDecrypt(
            blob,
            title: tr('Xác thực để tiếp tục'),
            cancel: tr('Dùng mật khẩu'),
          ),
        );
        key.fillRange(0, key.length, 0);
      } else {
        final ok = await external(
          () => _localAuth.authenticate(
            localizedReason: tr('Xác thực để tiếp tục'),
            // Windows không nhận tùy chọn này: Windows Hello gồm cả PIN.
            biometricOnly: !Platform.isWindows,
          ),
        );
        if (!ok) return false;
      }
    } on Object {
      return false; // còn đường nhập mật khẩu
    }
    _markVerified();
    return true;
  }

  /// Xác thực bằng mật khẩu kho hoặc mã khôi phục. Trả lời báo lỗi, hoặc `null` nếu đúng. Dùng chung bộ đếm
  /// nhập sai với màn mở khóa.
  Future<String?> reauthWithSecret(String input) async {
    final blocked = _guard.blockedMessage();
    if (blocked != null) return blocked;
    var ok = await verifyPassphrase(input);
    final byPassword = ok;
    if (!ok) ok = await _verifyRecovery(input);
    if (ok) {
      await _noteChecked(byPassword ? PreventionPolicy.password : PreventionPolicy.recovery);
      await _guard.reset();
      _markVerified();
      return null;
    }
    final message = await _guard.countFailure() ?? tr('Mật khẩu không đúng');
    final session = _session;
    if (session != null) {
      await _unlockStore?.record(session, [_unlockEvent(UnlockMethod.reauth, ok: false)]);
      await _pushUnlockHistory();
      notifyListeners();
    }
    return message;
  }

  Future<bool> _verifyRecovery(String input) async {
    final bytes = await VaultStorage.read(_file);
    if (bytes == null) return false;
    try {
      final probe = await isoOpenRecovery(bytes, RecoveryKey.parse(input));
      probe.close();
      return true;
    } on VaultException {
      return false;
    }
  }

  // ---- Vân tay (xem vault_biometric.dart) ----
  /// Tên cách mở khóa sinh trắc để hiện cho người dùng: "Windows Hello" trên Windows, "vân tay" ở nơi khác.
  static String get bioName =>
      Platform.isWindows ? 'Windows Hello' : tr('vân tay');

  // ---- Cloudflare (xem vault_cloudflare.dart) ----

  static String get _deviceName => Platform.isAndroid
      ? 'Android'
      : (Platform.isWindows ? 'Windows' : Platform.operatingSystem);

  /// Chỉ cho phép HTTPS, trừ máy cục bộ (để thử). Chặn gửi đăng nhập qua mạng không mã hóa.
  static bool isAllowedServerUrl(String url) => ServerConfig.isAllowedUrl(url);

  /// Lần đồng bộ đang chạy, để việc tắt đồng bộ chờ nó xong.
  Future<void>? _syncRun;

  // ---- Tự khóa khi ra nền ----

  Future<void> setLockAfter(int seconds) async {
    // Bỏ "Không tự khóa" thì xóa mật khẩu đã ghi nhớ: lần mở app sau phải nhập lại.
    if (seconds != LockPolicy.never) await _forget();
    await _updateSettings(() => _settings.lockAfterSeconds = seconds);
  }

  Future<void> setTheme(String mode) => _updateSettings(() => _settings.themeMode = mode);
  Future<void> setLanguage(String lang) =>
      _updateSettings(() => _settings.language = lang);
  Future<void> setAccent(int i) => _updateSettings(() => _settings.accent = i);
  Future<void> setGroupBy(GroupBy g) => _updateSettings(() => _settings.groupBy = g);

  /// Màu của thẻ: màu đã gán, hoặc màu mặc định theo tên.
  Color tagColor(String name) {
    final v = tagColors[name];
    return v != null ? Color(v) : TagPalette.defaultFor(name);
  }

  /// Gán màu cho thẻ ([color] null = bỏ gán, về màu mặc định).
  Future<void> setTagColor(String name, Color? color) => _updateSettings(() {
    final m = {...tagColors};
    if (color == null) {
      m.remove(name);
    } else {
      m[name] = color.toARGB32();
    }
    _settings.tagColors = m;
  });
  Future<void> setSortBy(SortBy s) => _updateSettings(() => _settings.sortBy = s);

  /// Ghi nhớ loại mục vừa tạo (không báo giao diện dựng lại).
  void rememberType(ItemType t) {
    if (t == lastType) return;
    _settings.lastType = t;
    unawaited(_updateSettings(() {}));
  }

  Future<void> setShowLogos(bool on) async {
    BrandConfig.enabled = on;
    await _updateSettings(() => _settings.showLogos = on);
  }

  Future<void> setBlockScreenshots(bool on) async {
    await _updateSettings(() => _settings.blockScreenshots = on);
    await PlatformBridge.setSecure(on: on);
  }

  Future<void> _updateSettings(void Function() change) {
    change();
    notifyListeners();
    // Ghi lần lượt: hai lần ghi chen nhau có thể để lại nội dung cũ hoặc file hỏng (trong đó có cấu hình đồng bộ).
    // Nội dung được lấy lúc tới lượt ghi nên luôn là giá trị mới nhất; ghi nguyên tử như file kho.
    return _savingSettings = _savingSettings.then((_) async {
      try {
        await VaultStorage.writeAtomic(_settingsFile, utf8.encode(_settingsJson()));
      } on Object {
        // Không lưu được cài đặt thì vẫn dùng được trong phiên này.
      }
    });
  }

  String _settingsJson() => _settings.encode(customServerUrl: customServerUrl);

  /// Bọc các thao tác mở app ngoài (chọn file, camera) để không bị tự khóa giữa chừng.
  Future<T> external<T>(Future<T> Function() f) async {
    _external = true;
    try {
      return await f();
    } finally {
      _external = false;
      _pausedAt = null;
    }
  }

  void onBackground() {
    if (phase != Phase.unlocked ||
        _external ||
        noPassword ||
        lockAfterSeconds == LockPolicy.never) {
      return;
    }
    if (lockAfterSeconds == 0) {
      unawaited(lock());
    } else {
      _pausedAt ??= DateTime.now();
    }
  }

  void onForeground() {
    unawaited(syncNow());
    final p = _pausedAt;
    _pausedAt = null;
    if (p != null &&
        phase == Phase.unlocked &&
        DateTime.now().difference(p).inSeconds >= lockAfterSeconds) {
      unawaited(lock());
    }
  }

  /// Bản sao lưu đã mã hóa (chính là file kho).
  Future<Uint8List> backupBytes() async {
    await _writeNow();
    return _file.readAsBytes();
  }

  /// Chỉ dùng trong test: vào thẳng trạng thái đã mở, không cần đĩa hay mật mã.
  @visibleForTesting
  void debugUnlock([VaultData? initial]) {
    clock = HlcClock(node: 'test');
    data = initial ?? const VaultData();
    _markVerified();
    phase = Phase.unlocked;
    notifyListeners();
  }

  /// Chỉ dùng trong test giao diện: giả như máy chủ vừa từ chối phiên của tài khoản [username].
  @visibleForTesting
  void debugRejectSession(String username) {
    _syncTarget = ServerTarget(username: username);
    _settings.sessionRejected = true;
    syncStatus = SyncStatus.error;
    notifyListeners();
  }

  /// Ghi kho, lần lượt từng lần một. Người gọi nhận lỗi của chính lần ghi này; lần ghi hỏng không chặn các lần sau
  /// (nối thẳng vào một Future đã lỗi thì mọi lần sau đều bị bỏ qua cho tới khi mở lại app).
  Future<void> _writeNow() {
    final s = _session;
    if (s == null) return _saving;
    final write = _saving.then((_) async {
      await VaultStorage.writeAtomic(_file, await s.save());
    });
    _saving = write.catchError((Object _) {});
    return write;
  }

  /// Báo giao diện dựng lại. Các phần mở rộng trong file `part` không gọi thẳng được [notifyListeners] (protected).
  void _notify() => notifyListeners();

  // ---- Báo thay đổi theo nhóm ----
  //
  // Nghe thẳng controller thì dựng lại sau MỌI thay đổi (gõ sửa một mục, mỗi nhịp đồng bộ, bật tắt `busy`). Màn hình
  // chỉ cần một phần trạng thái thì nghe nhóm tương ứng. Nhóm không cần ai tự báo: mỗi lần [notifyListeners], trạng thái
  // của từng nhóm được so với lần trước (giá trị hoặc danh tính đối tượng, vì dữ liệu ở đây không bao giờ bị sửa tại
  // chỗ) và chỉ nhóm nào thật sự đổi mới được báo. Thêm trạng thái mới mà màn hình nghe theo nhóm cần thấy thì phải
  // thêm nó vào [_topicState] của nhóm đó.

  final _phaseTopic = _Topic();
  final _statusTopic = _Topic();
  final _vaultTopic = _Topic();
  final _prefsTopic = _Topic();
  final _appearanceTopic = _Topic();
  final _syncTopic = _Topic();
  final _historyTopic = _Topic();

  /// Mở, khóa, về màn đầu ([phase]).
  Listenable get phaseChanges => _phaseTopic;

  /// [phase], [busy], [error], mã khôi phục chờ lưu, chế độ không mật khẩu và sinh trắc.
  Listenable get statusChanges => _statusTopic;

  /// Dữ liệu trong kho ([data]) và các mục xung đột.
  Listenable get vaultChanges => _vaultTopic;

  /// Cài đặt dùng khi hiển thị danh sách và mục: gom nhóm, sắp xếp, thẻ, logo, nhắc nhở đã hoãn, tự khóa.
  Listenable get prefsChanges => _prefsTopic;

  /// Ngôn ngữ, chủ đề sáng tối và màu nhấn: đổi là phải dựng lại cả MaterialApp.
  Listenable get appearanceChanges => _appearanceTopic;

  /// Nơi đồng bộ, trạng thái đồng bộ, tài khoản và máy chủ.
  Listenable get syncChanges => _syncTopic;

  /// Lịch sử mở khóa.
  Listenable get historyChanges => _historyTopic;

  Map<_Topic, List<Object?>> _topicState() => {
    _phaseTopic: [phase],
    _statusTopic: [phase, busy, error, pendingRecovery, noPassword, biometricEnabled, bioNeedsReenable],
    _vaultTopic: [data, conflicts],
    _prefsTopic: [
      groupBy,
      sortBy,
      lastType,
      showLogos,
      tagColors,
      extraTags,
      snoozed,
      lockAfterSeconds,
      blockScreenshots,
      _settings.checks,
    ],
    _appearanceTopic: [language, themeMode, accent],
    _syncTopic: [
      provider,
      syncStatus,
      syncError,
      lastSync,
      cfSession,
      sessionRejected,
      serverKeysUntrusted,
      resetPending,
      _settings.sync,
      _server.customUrl,
      _server.inviteCode,
      _server.headers,
    ],
    _historyTopic: [unlockEvents],
  };

  Map<_Topic, List<Object?>>? _lastTopicState;

  bool _disposed = false;

  @override
  void notifyListeners() {
    // Một lần đồng bộ đang chạy có thể xong sau khi bộ điều khiển đã bị hủy.
    if (_disposed) return;
    super.notifyListeners();
    final now = _topicState();
    final last = _lastTopicState;
    _lastTopicState = now;
    for (final e in now.entries) {
      final before = last?[e.key];
      if (before == null || !_sameState(before, e.value)) e.key.fire();
    }
  }

  static bool _sameState(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i]) && a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    _syncTimer?.cancel();
    _notifyTimer?.cancel();
    for (final t in [_phaseTopic, _statusTopic, _vaultTopic, _prefsTopic, _appearanceTopic, _syncTopic, _historyTopic]) {
      t.dispose();
    }
    super.dispose();
  }
}

/// Một nhóm thay đổi của [VaultController] (xem [VaultController.vaultChanges] và các nhóm khác).
final class _Topic extends ChangeNotifier {
  void fire() => notifyListeners();
}
