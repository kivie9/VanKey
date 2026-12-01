// Giao diện lưu trữ. Bản D1 dùng thật; bản bộ nhớ dùng cho test và chạy thử cục bộ.

export interface User {
  id: string;
  /** Tên đăng nhập, đã chuẩn hóa (chữ thường). */
  username: string;
  salt: Uint8Array;
  pwHash: Uint8Array;
  /** Số vòng PBKDF2 đã dùng để tạo pwHash (tài khoản cũ: 100000; tự băm lại khi đăng nhập). */
  kdfIter: number;
  createdAt: number;
  /** Phiên bản Điều khoản đã đồng ý khi đăng ký ("" với tài khoản cũ). */
  termsVersion?: string;
  /** Thời điểm đồng ý (giây, 0 nếu không có). */
  termsAt?: number;
  /** Mã kiểm tra dẫn xuất từ recovery key; null = chưa bật khôi phục bằng recovery key. */
  recovery?: Verifier | null;
  /** Mã kiểm tra dẫn xuất từ vault key; null = chưa đăng ký đặt lại từ thiết bị còn kho. */
  vaultReset?: Verifier | null;
  /** Người dùng đã tắt việc đặt lại từ thiết bị còn kho: app không tự đăng ký lại. */
  resetOff?: boolean;
  /** Yêu cầu đặt lại đã gửi, chưa hoàn tất hay hủy. Có thể đã hết hiệu lực: xem `pendingInfo` trong handler. */
  pendingReset?: PendingReset | null;
}

/** Bản băm PBKDF2 của một mã kiểm tra, cùng cách với mật khẩu. */
export interface Verifier {
  salt: Uint8Array;
  hash: Uint8Array;
  iter: number;
}

export interface PendingReset {
  deviceId: string;
  /** Giây UNIX. */
  requestedAt: number;
  readyAt: number;
}

export interface PasswordUpdate {
  salt: Uint8Array;
  pwHash: Uint8Array;
  kdfIter: number;
}

export interface Device {
  id: string;
  userId: string;
  name: string;
  /** SHA-256 (hex) của refresh token hiện hành. Server không giữ bản gốc. */
  refreshHash: string;
  createdAt: number;
  lastSeen: number;
  expiresAt: number;
  revoked: boolean;
  /** Hash của refresh token ngay trước token hiện hành; dùng để phát hiện tái sử dụng. null nếu chưa xoay vòng. */
  prevRefreshHash?: string | null;
  /** Giây UNIX lúc xoay vòng refresh token gần nhất (0 nếu chưa xoay). */
  rotatedAt?: number;
}

/** Thông tin chung của một kho: header (khe khóa đã bọc) và bộ đếm thay đổi. Không có dữ liệu mục. */
export interface VaultMeta {
  userId: string;
  vaultId: string;
  /** JSON header của file `.vkv`. */
  header: string;
  headerVersion: number;
  /** Tăng khi đổi vault key; ghi kèm số cũ thì bị từ chối. */
  keyEpoch: number;
  /** Số thứ tự của lần ghi gần nhất. */
  seq: number;
}

/** Một mục đã mã hóa. Máy chủ không biết bên trong là mục, dấu xóa hay danh sách nhóm. */
export interface VaultRecord {
  id: string;
  rev: number;
  seq: number;
  blob: Uint8Array;
}

export interface RecordChange {
  id: string;
  /** 0 = chỉ tạo mới; số khác = chỉ ghi khi dòng đang ở đúng phiên bản đó. */
  expectedRev: number;
  blob: Uint8Array;
}

/** `ok`: `rev` là phiên bản mới. Xung đột: `rev` là phiên bản hiện có (0 nếu không có dòng). */
export interface WriteResult {
  id: string;
  ok: boolean;
  rev: number;
}

export interface Usage {
  count: number;
  bytes: number;
  /** Số dòng và số byte hiện có của các id được hỏi (sẽ bị thay). */
  matched: number;
  matchedBytes: number;
}

/** Một sự kiện mở khóa đã mã hóa trên máy người dùng. */
export interface UnlockEvent {
  id: string;
  /** Giây UNIX lúc máy chủ nhận. */
  createdAt: number;
  blob: Uint8Array;
}

export interface Attempt {
  count: number;
  /** Giây UNIX; 0 nếu không bị khóa. */
  lockedUntil: number;
}

export interface Store {
  userByUsername(username: string): Promise<User | null>;
  userById(id: string): Promise<User | null>;
  countUsers(): Promise<number>;
  /** Trả về false nếu tên đăng nhập đã tồn tại. */
  createUser(u: User): Promise<boolean>;
  /** Thay thông tin đăng nhập (đổi mật khẩu hoặc băm lại với số vòng mới). */
  setPassword(userId: string, salt: Uint8Array, pwHash: Uint8Array, kdfIter: number): Promise<void>;
  /** Xóa hẳn tài khoản cùng kho, lịch sử mở khóa và mọi thiết bị của nó, trong một giao dịch. */
  deleteUser(userId: string): Promise<void>;

  createDevice(d: Device): Promise<void>;
  deviceById(id: string): Promise<Device | null>;
  /** Thiết bị cùng tài khoản của nó trong một lần đọc (chạy ở mọi yêu cầu cần đăng nhập). */
  deviceWithUser(deviceId: string): Promise<{ device: Device; user: User } | null>;
  /** Xóa dòng thiết bị đã gỡ hoặc hết hạn của tài khoản. */
  purgeDeadDevices(userId: string, now: number): Promise<void>;
  deviceByRefreshHash(hash: string): Promise<Device | null>;
  /** Thiết bị mà token ngay trước đó có hash này (token đã bị thay). */
  deviceByPrevRefreshHash(hash: string): Promise<Device | null>;
  updateDevice(id: string, patch: Partial<Pick<Device, 'refreshHash' | 'prevRefreshHash' | 'rotatedAt' | 'lastSeen' | 'expiresAt' | 'revoked'>>): Promise<void>;
  devicesOf(userId: string): Promise<Device[]>;
  /** Gỡ mọi thiết bị của tài khoản trừ `keepId`. */
  revokeDevicesExcept(userId: string, keepId: string): Promise<void>;

  getVaultMeta(userId: string): Promise<VaultMeta | null>;
  /** Tạo kho (headerVersion 1, keyEpoch 1, seq 0). Trả về false nếu tài khoản đã có kho. */
  createVaultMeta(userId: string, vaultId: string, header: string): Promise<boolean>;
  /** Thay header, chỉ khi đang ở đúng `expectedVersion`. [dropRecovery]: xóa luôn mã kiểm tra recovery, cùng giao dịch. */
  updateVaultHeader(userId: string, expectedVersion: number, header: string, dropRecovery?: boolean): Promise<boolean>;

  setRecovery(userId: string, v: Verifier | null): Promise<void>;
  /** Thay header và mã kiểm tra recovery cùng lúc; header không ở đúng phiên bản thì không đổi gì. */
  updateHeaderAndRecovery(userId: string, expectedVersion: number, header: string, v: Verifier): Promise<boolean>;
  /**
   * Đặt lại mật khẩu bằng recovery key, trong một giao dịch: gỡ mọi thiết bị, thay mật khẩu, mã kiểm tra và header, bỏ
   * yêu cầu đang chờ. Chỉ khi mã kiểm tra vẫn là [oldHash] và header ở đúng [expectedVersion].
   */
  completeRecovery(userId: string, oldHash: Uint8Array, expectedVersion: number, header: string, password: PasswordUpdate, next: Verifier): Promise<boolean>;

  /** Đặt mã kiểm tra vault key. [v] null: xóa mã và yêu cầu đang chờ. */
  setVaultReset(userId: string, v: Verifier | null, off: boolean): Promise<void>;
  /** Ghi yêu cầu đặt lại, chỉ khi yêu cầu đang lưu vẫn là của [previousDevice] (null = chưa có). */
  startReset(userId: string, previousDevice: string | null, pending: PendingReset): Promise<boolean>;
  clearReset(userId: string): Promise<void>;
  /**
   * Hoàn tất đặt lại, trong một giao dịch: gỡ thiết bị khác, thay mật khẩu và header, bỏ yêu cầu. Chỉ khi yêu cầu vẫn là
   * [pending] và header ở đúng [expectedVersion].
   */
  completeReset(userId: string, pending: PendingReset, expectedVersion: number, header: string, password: PasswordUpdate, dropRecovery: boolean): Promise<boolean>;
  /** Dung lượng đang dùng, kèm phần thuộc về các id sắp ghi. */
  usage(userId: string, ids: string[]): Promise<Usage>;
  /** Các dòng có `seq > since`, sắp theo `seq`, nhiều nhất `limit` dòng. */
  changesSince(userId: string, since: number, limit: number): Promise<VaultRecord[]>;
  /**
   * Ghi nhiều dòng trong MỘT giao dịch; mỗi dòng tự thành công hoặc xung đột. Mỗi lần ghi lấy một `seq` mới,
   * nên máy đang đọc thấy `seq` nào thì mọi `seq` nhỏ hơn đã nằm trong dữ liệu.
   */
  writeRecords(userId: string, keyEpoch: number, changes: RecordChange[], now: number): Promise<WriteResult[]>;

  /**
   * Thêm sự kiện (bỏ qua id đã có) rồi chỉ giữ `keep` dòng mới nhận nhất của tài khoản, trong một giao dịch.
   */
  addUnlockEvents(userId: string, events: { id: string; blob: Uint8Array }[], now: number, keep: number): Promise<void>;
  /** Sự kiện của tài khoản, mới nhận nhất trước, nhiều nhất `limit` dòng. */
  unlockEvents(userId: string, limit: number): Promise<UnlockEvent[]>;

  /** Bộ đếm của các khóa đã có dòng; khóa chưa có dòng thì không có trong kết quả. */
  getAttempts(keys: string[]): Promise<Map<string, Attempt>>;
  /** Tăng số lần sai thêm 1 một cách nguyên tử (tạo dòng nếu chưa có) và trả về số lần sai mới. */
  bumpFailure(key: string, now: number): Promise<number>;
  /** Đặt thời điểm hết khóa (giây UNIX). */
  lockUntil(key: string, until: number): Promise<void>;
  clearAttempts(keys: string[]): Promise<void>;
  /** Xóa các dòng không còn cập nhật từ trước `before` (giây UNIX). */
  purgeAttempts(before: number): Promise<void>;
}
