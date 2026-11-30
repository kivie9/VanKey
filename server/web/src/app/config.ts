// Mọi hằng số của bản web ở một chỗ (không rải số "ma thuật" trong code).
// Tham số mật mã nằm riêng trong `core/`. Không có khóa hay bí mật nào được ghi cứng.

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const HOUR = 60 * MINUTE;

/** Thời gian (mili giây). */
export const Timing = {
  /** Gọi API quá chừng này thì coi như mất mạng. */
  apiTimeout: 20 * SECOND,
  /** Không thao tác chừng này thì khóa (kể cả khi tải lại trang). Đóng tab thì khóa ngay. */
  idleLock: 15 * MINUTE,
  /** Xem hoặc sao chép mật khẩu: đã nhập mật khẩu trong chừng này thì không hỏi lại. */
  reverify: 2 * MINUTE,
  /** Access token còn ít hơn chừng này thì làm mới trước khi dùng. */
  tokenRefreshMargin: 30 * SECOND,
  /** Gia hạn phiên của tab: ghi tối đa một lần trong chừng này. */
  tabExpiryWriteEvery: 15 * SECOND,
  /** Khóa tab bỏ lại (tab đóng mà không dọn) quá chừng này thì xóa. */
  orphanTabKey: 24 * HOUR,
  /** Chép mật khẩu xong thì tự xóa clipboard sau chừng này. */
  clipboardClear: 30 * SECOND,
  /** Thông báo ngắn ("Đã sao chép"...) tự ẩn sau chừng này. */
  toast: 2200,
  /** Hỏi máy chủ có bản web mới không. */
  updateCheck: HOUR,
} as const;

/**
 * Giá trị phía máy chủ mà bản web cần biết. Phải khớp `server/src/handler.ts` (có test đối chiếu trong
 * web/test/config.test.ts); không import thẳng để bản web không kéo theo code máy chủ.
 */
export const ServerLimits = {
  /** `REFRESH_TTL`: phiên hết hạn sau chừng này giây tính từ lúc đăng nhập. */
  sessionTtlSeconds: 90 * 24 * 3600,
  /** `MAX_UNLOCK_EVENTS`: số dòng lịch sử mở khóa máy chủ giữ cho mỗi tài khoản. */
  maxUnlockEvents: 500,
  /** Máy chủ báo khóa tạm mà không nói chờ bao lâu thì hiện chừng này giây. */
  defaultRetryAfterSeconds: 30,
} as const;

/** Tên và khóa lưu trên trình duyệt. */
export const StorageKeys = {
  /** IndexedDB. */
  dbName: 'vankey',
  dbStore: 'kv',
  /** Khóa trong IndexedDB (xem db.ts). */
  vault: 'vault',
  session: 'session',
  profile: 'profile',
  tabPrefix: 'tab:',
  /** sessionStorage: khóa kho đã mã hóa của tab (xem tab-session.ts). */
  tabUnlock: 'vankey.unlock',
  /** localStorage: tùy chọn hiển thị, thêm tên tùy chọn phía sau. */
  prefPrefix: 'vankey.',
  /** Web Lock để nhiều tab không cùng làm mới một refresh token. */
  sessionLock: 'vankey-session',
} as const;

/** Ngôn ngữ hiển thị ngày giờ và so tên. */
export const LOCALE = 'vi-VN';
