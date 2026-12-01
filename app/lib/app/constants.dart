/// Mọi hằng số của lớp giao diện/ứng dụng ở một chỗ (không rải số "ma thuật" trong code).
/// Tham số mật mã nằm riêng trong `core/crypto`. Không có khóa hay bí mật nào được ghi cứng.
library;

import '../core/security/password_strength.dart';
import 'i18n.dart';

/// Thời gian tự động (ẩn/xóa dữ liệu nhạy cảm, chờ, đệm).
abstract final class Timing {
  /// Chờ máy chủ trả lời khôi phục tài khoản có đang bật không, trước khi tạo mã mới. Quá thì coi là không biết.
  static const recoveryProbe = Duration(seconds: 5);

  /// Chép vào clipboard xong thì tự xóa sau chừng này (chỉ khi clipboard còn đúng nội dung đó).
  static const clipboardClear = Duration(seconds: 30);

  /// Thông báo "Đã chép".
  static const copiedSnack = Duration(seconds: 2);

  /// Thông báo có nút Hoàn tác tự đóng sau chừng này.
  static const undoSnack = Duration(seconds: 6);

  /// Mọi thứ đã hiện ra ở màn chi tiết tự ẩn lại sau chừng này.
  static const autoHideSecrets = Duration(seconds: 30);

  /// Gộp nhiều thay đổi liên tiếp rồi mới ghi file kho.
  static const saveDebounce = Duration(milliseconds: 500);

  /// Tắt đồng bộ chờ lần đang chạy tối đa chừng này.
  static const disableSyncWait = Duration(seconds: 5);

  /// Gộp thay đổi rồi mới đồng bộ.
  static const syncDebounce = Duration(seconds: 3);

  /// Gộp thay đổi rồi mới đặt lại thông báo nhắc nhở.
  static const notifyDebounce = Duration(seconds: 2);

  /// Nhịp cập nhật mã 2FA.
  static const clockTick = Duration(seconds: 1);

  /// Hỏi sinh trắc học quá lâu thì coi như không có.
  static const biometricProbe = Duration(milliseconds: 400);

  /// Hoạt ảnh.
  static const fast = Duration(milliseconds: 180);
  static const pageIn = Duration(milliseconds: 280);
  static const pageOut = Duration(milliseconds: 240);

  /// Gọi dịch vụ ngoài (HaveIBeenPwned, GitHub): chờ kết nối và chờ trả lời tối đa chừng này.
  static const webConnect = Duration(seconds: 10);
  static const webResponse = Duration(seconds: 15);

  /// Thông báo "có lần nhập sai trước lần mở khóa này".
  static const failedAttemptsSnack = Duration(seconds: 10);

  /// Nhịp đọc khung hình camera để tìm mã QR.
  static const qrScanInterval = Duration(milliseconds: 700);
}

/// Thông tin cố định của ứng dụng.
abstract final class AppInfo {
  /// Tên hiển thị, tiêu đề cửa sổ/thông báo và User-Agent khi gọi dịch vụ ngoài.
  static const name = 'VanKey';
}

/// Khóa kho và chống đoán mật khẩu.
abstract final class LockPolicy {
  /// Giá trị hợp lệ lớn nhất của "tự khóa sau" (giây) khi đọc từ settings.json.
  static const maxAutoLockSeconds = 3600;

  /// Các mức người dùng được chọn (giây). 0 = khóa ngay khi thoát app.
  static const autoLockChoices = [never, 0, 30, 60, 300, 900];

  /// Không tự khóa: khóa mở kho được cất trong kho khóa của hệ điều hành, mở app (kể cả sau khi tắt hẳn hay khởi
  /// động lại máy) là vào thẳng. Người dùng phải tự chọn và xác nhận cảnh báo.
  static const never = -1;

  /// Sau khi xác thực, trong chừng này giây không hỏi lại trước thao tác nhạy cảm.
  static const reauthGraceSeconds = 120;

  /// Mặc định cho kho mới: khóa sau 5 phút ở nền, và luôn hỏi mật khẩu khi mở lại app.
  static const defaultSeconds = 300;

  /// Từ lần sai thứ mấy thì bắt đầu bắt chờ.
  static const freeAttempts = 3;

  /// Thời gian chờ ban đầu, nhân đôi sau mỗi lần sai, tối đa [maxWaitSeconds].
  static const baseWaitSeconds = 5;
  static const maxWaitSeconds = 300;

  /// Số lần nhân đôi tối đa (để không tràn số).
  static const maxDoublings = 6;

  /// Thời gian chờ (giây) sau [failures] lần sai liên tiếp; 0 nếu chưa phải chờ.
  static int waitSecondsAfter(int failures) {
    if (failures < freeAttempts) return 0;
    final doublings = (failures - freeAttempts).clamp(0, maxDoublings);
    return (baseWaitSeconds * (1 << doublings)).clamp(baseWaitSeconds, maxWaitSeconds);
  }
}

/// Vì sao mật khẩu mới bị từ chối.
enum PasswordIssue { tooShort, tooWeak }

/// Quy tắc cho mật khẩu và tên đăng nhập khi tạo mới (khớp quy tắc phía máy chủ trong server/src/handler.ts).
abstract final class AccountPolicy {
  /// Một mật khẩu bảo vệ cả tài khoản lẫn kho, và ai có file kho cũng đoán ngoại tuyến được: phải đủ dài **và** đủ khó.
  /// Chỉ áp dụng khi đặt hoặc đổi mật khẩu; kho cũ có mật khẩu yếu hơn vẫn mở được.
  static const minPasswordLength = 10;

  /// Độ mạnh tối thiểu (bit ước lượng, xem [PasswordStrength]): 40 bit = mức "khá". Với Argon2id ~1 giây mỗi lần
  /// thử trên điện thoại, đoán hết 2^40 khả năng tốn hàng chục năm GPU.
  static const minPasswordBits = 40.0;

  /// Lý do mật khẩu mới chưa đạt, hoặc `null` nếu đạt.
  static PasswordIssue? checkNewPassword(String password) {
    if (password.runes.length < minPasswordLength) return PasswordIssue.tooShort;
    if (PasswordStrength.estimate(password).bits < minPasswordBits) return PasswordIssue.tooWeak;
    return null;
  }

  /// Lời báo (đã dịch) nếu [password] chưa đạt để làm mật khẩu mới, hoặc `null` nếu đạt.
  static String? newPasswordError(String password) => switch (checkNewPassword(password)) {
        PasswordIssue.tooShort => tr('Mật khẩu cần ít nhất {p0} ký tự', {'p0': minPasswordLength}),
        PasswordIssue.tooWeak => tr('Mật khẩu quá dễ đoán. Dài hơn, hoặc ghép vài từ không liên quan.'),
        null => null,
      };
  /// Tên đăng nhập bắt đầu bằng chữ hoặc số. Tên **tạo mới** dài [usernameMinLength]–[usernameMaxLength] ký tự; đăng
  /// nhập và khôi phục vẫn nhận tên từ [loginMinLength] ký tự, để tài khoản tạo trước đó không bị khóa ngoài.
  /// Khớp `USERNAME_RE` và `NEW_USERNAME_MIN` trong server/src/handler.ts (có test đối chiếu).
  static const usernameMinLength = 6;
  static const loginMinLength = 3;
  static const usernameMaxLength = 32;
  static const usernamePattern = r'^[a-z0-9][a-z0-9._-]{2,31}$';
  static final _username = RegExp(usernamePattern);

  /// Mô tả quy tắc tên đăng nhập khi tạo tài khoản (đã dịch).
  static String get usernameRule => tr('{p0} đến {p1} ký tự: chữ thường, số, dấu chấm, gạch dưới hoặc gạch ngang, bắt đầu bằng chữ hoặc số',
      {'p0': usernameMinLength, 'p1': usernameMaxLength});

  /// Lời báo tên đăng nhập không hợp lệ (đã dịch). [registering]: đang tạo tài khoản mới.
  static String usernameError({required bool registering}) => tr('Tên đăng nhập gồm {p0} đến {p1} ký tự: chữ thường, số, dấu chấm, gạch dưới hoặc gạch ngang, bắt đầu bằng chữ hoặc số.',
      {'p0': registering ? usernameMinLength : loginMinLength, 'p1': usernameMaxLength});

  /// Lời báo ngay dưới ô nhập khi tên đã gõ mà sai quy tắc; `null` khi còn để trống hoặc đã hợp lệ.
  static String? usernameFieldError(String raw, {required bool registering}) =>
      raw.trim().isEmpty || checkUsername(raw, registering: registering) != null ? null : usernameError(registering: registering);

  /// Tên đã chuẩn hóa nếu dùng được cho việc đang làm, không thì `null`.
  static String? checkUsername(String raw, {required bool registering}) {
    final name = normalizeUsername(raw);
    return name == null || (registering && name.length < usernameMinLength) ? null : name;
  }

  /// Chuẩn hóa tên đăng nhập (bỏ khoảng trắng đầu cuối, chữ thường); null nếu không hợp lệ.
  static String? normalizeUsername(String raw) {
    final u = raw.trim().toLowerCase();
    return _username.hasMatch(u) ? u : null;
  }
}

/// Máy chủ đồng bộ: chỉ cho http với các host phát triển (máy này, máy ảo Android).
/// Bản MVP: màn đầu là đăng nhập / đăng ký; máy chủ (VanKey hoặc self-host) đổi ở màn cấu hình máy chủ.
/// Google Drive và màn chọn nơi lưu bị ẩn. Đặt `false` để hiện lại màn chọn đầy đủ.
abstract final class Mvp {
  static const serverOnly = true;
}

abstract final class ServerPolicy {
  static const secureScheme = 'https';
  static const devScheme = 'http';
  static const devHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

  /// Địa chỉ chính của máy chủ VanKey (dùng khi người dùng không chọn self-host).
  static const defaultUrl = 'https://vankeyapp.onigix.com';

  /// Địa chỉ phụ của cùng máy chủ đó: dùng khi không kết nối được [defaultUrl].
  static const backupUrl = 'https://vankey.devcloudly.workers.dev';

  /// Tên hiện cho người dùng ở lựa chọn máy chủ VanKey.
  static const officialName = 'vankeyapp.onigix.com';

  /// Điền sẵn vào ô địa chỉ máy chủ tự dựng. Ô chỉ có đúng chuỗi này coi như chưa nhập.
  static const urlPrefill = '$secureScheme://';
}

/// Tên file và khóa JSON lưu cục bộ.
abstract final class Storage {
  static const settingsFile = 'settings.json';
  static const backupFileName = 'vankey-backup.vkv';
  static const backupMime = 'application/octet-stream';

  /// Xuất không mã hóa.
  static const csvExportName = 'vankey-export.csv';
  static const csvMime = 'text/csv';
  static const otpauthExportName = 'vankey-2fa.txt';
  static const textMime = 'text/plain';
}

/// Khóa trong settings.json.
abstract final class SettingsKey {
  static const lockAfter = 'lockAfter';
  static const theme = 'theme';
  static const language = 'language';
  static const accent = 'accent';
  static const groupBy = 'groupBy';
  static const sortBy = 'sortBy';
  static const tagColors = 'tagColors';
  static const extraTags = 'extraTags';
  static const blockScreenshots = 'blockScreenshots';
  static const showLogos = 'showLogos';
  static const lastType = 'lastType';
  static const snooze = 'snooze';
  static const sync = 'sync';
  static const serverUrl = 'serverUrl';
  static const sessionRejected = 'sessionRejected';
  static const checks = 'checks';
}

/// Lời nhắc phòng quên mật khẩu và recovery key. Không chặn việc dùng app.
abstract final class PreventionPolicy {
  static const password = 'password';
  static const recovery = 'recovery';
  static const all = [password, recovery];

  static const passwordEvery = Duration(days: 14);
  static const recoveryEvery = Duration(days: 90);

  /// Mốc mới hơn chừng này thì không cần ghi lại.
  static const noteEvery = Duration(days: 1);

  /// "Để sau" thì chừng này nữa mới hỏi lại.
  static const snooze = Duration(days: 7);

  static String snoozeKey(String what) => '${what}Snooze';

  /// Lời nhắc đến hạn theo các mốc [checks], hoặc `null`. Chưa có mốc thì chưa nhắc.
  static String? due(Map<String, DateTime> checks, DateTime now) {
    for (final what in all) {
      final last = checks[what];
      final until = checks[snoozeKey(what)];
      if (last == null || (until != null && now.isBefore(until))) continue;
      if (now.difference(last) >= (what == password ? passwordEvery : recoveryEvery)) return what;
    }
    return null;
  }
}

/// Giá trị ngôn ngữ (lưu trong settings.json).
abstract final class LangCode {
  static const vi = 'vi';
  static const en = 'en';
  static const system = 'system';

  /// Các lựa chọn theo thứ tự hiện trong hộp chọn.
  static const choices = [system, vi, en];

  /// Tên hiện cho người dùng. Tên ngôn ngữ viết bằng chính ngôn ngữ đó, không dịch.
  static String label(String code) => switch (code) {
        vi => 'Tiếng Việt',
        en => 'English',
        _ => tr('Hệ thống'),
      };
}

/// Giá trị chế độ sáng/tối (lưu trong settings.json).
abstract final class ThemeCode {
  static const light = 'light';
  static const dark = 'dark';
  static const system = 'system';
  static const all = {light, dark, system};
}

/// Hiển thị giá trị bí mật khi đang ẩn.
abstract final class Mask {
  static const dots = '••••••••••';
  static const dotsLong = '••••••••••••';
  static const letterSpacing = 2.0;

  /// Mục lịch sử mật khẩu dùng chung bộ nhớ "đã hiện" với trường thường: cộng thêm số này để không đụng chỉ số.
  static const historyRevealBase = 1000;
}

/// Kích thước dùng lại.
abstract final class Sizes {
  static const qrCode = 300.0;
  static const healthGauge = 120.0;
}
