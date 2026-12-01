import type { Device, PasswordUpdate, RecordChange, Store, User, Verifier } from './store.ts';
import { signAccess, verifyAccess } from './tokens.ts';
import { fromBase64, pbkdf2, randomBytes, randomId, sha256, timingSafeEqual, toB64url, toBase64, toHex, utf8 } from './util.ts';
import { ErrorCode } from './errors.ts';

export interface Config {
  /** Bí mật ký access token (chuỗi ngẫu nhiên dài, đặt bằng `wrangler secret`). */
  tokenSecret: string;
  /**
   * Mã mời tùy chọn (`wrangler secret put REGISTER_CODE`). Bỏ trống = ai cũng đăng ký được (có giới hạn).
   * Đã đặt thì bắt buộc phải nhập đúng mã mới tạo được tài khoản; đặt ngắn hơn 12 ký tự = đóng đăng ký.
   */
  registerCode?: string;
  /** Số tài khoản tối đa (bảo vệ hạn mức miễn phí của Cloudflare). Mặc định 200. */
  maxUsers?: number;
  /** Thời gian chờ (giây) trước khi được đặt lại mật khẩu từ thiết bị còn kho. Chỉ máy chủ thử cục bộ đổi giá trị này. */
  resetDelay?: number;
}

export interface Deps {
  store: Store;
  config: Config;
  /** Giây UNIX. Đưa vào để test điều khiển được thời gian. */
  now?: () => number;
}

export const ACCESS_TTL = 15 * 60;
export const REFRESH_TTL = 90 * 24 * 3600;
/**
 * Token ngay trước token hiện hành còn được chấp nhận trong chừng này giây sau khi bị thay: máy gửi lại vì mất phản hồi
 * (mạng di động chập chờn) hoặc hai yêu cầu làm mới song song không bị đăng xuất. Quá khoảng này mà còn dùng lại thì
 * coi là lộ token và gỡ thiết bị.
 */
export const REFRESH_REUSE_GRACE = 60;
// Giới hạn của đồng bộ theo từng mục.
export const MAX_HEADER_BYTES = 64 * 1024;
export const MAX_RECORD_BYTES = 256 * 1024;
/** Mỗi thay đổi tốn 2 câu lệnh D1; D1 giới hạn số truy vấn cho mỗi yêu cầu. */
export const MAX_CHANGES = 20;
export const MAX_CHANGES_BYTES = 2 * 1024 * 1024;
export const MAX_RECORDS = 5000;
export const MAX_ACCOUNT_BYTES = 10 * 1024 * 1024; // đăng ký mở: chặn một tài khoản chiếm hết dung lượng
export const PAGE_RECORDS = 100;
export const PAGE_BYTES = 2 * 1024 * 1024; // một trang dừng sớm khi đã đủ chừng này byte
const MIN_RECORD_BYTES = 24 + 16 + 1; // nonce + tag + ít nhất 1 byte
// Lịch sử mở khóa. Mỗi sự kiện một câu INSERT, nên số lượng mỗi yêu cầu cũng bị giới hạn số truy vấn D1.
export const MAX_UNLOCK_PUSH = 20;
export const MAX_UNLOCK_EVENTS = 500; // mỗi tài khoản; vượt thì bỏ dòng cũ nhất
export const MAX_UNLOCK_BYTES = 1024;
const RECORD_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;
/** Phiên bản Điều khoản và Chính sách quyền riêng tư hiện hành. Đổi khi nội dung thay đổi; app phải gửi đúng số này khi đăng ký. */
export const TERMS_VERSION = '2026-11-27';
export const DEFAULT_MAX_USERS = 200;
export const MIN_REGISTER_CODE = 12;
export const MAX_DEVICES = 20; // mỗi tài khoản; vượt thì thiết bị lâu không dùng nhất bị gỡ
/** Đặt lại mật khẩu từ thiết bị còn kho: chờ chừng này để chủ tài khoản kịp hủy, rồi có chừng này để hoàn tất. */
export const RESET_DELAY = 48 * 3600;
export const RESET_WINDOW = 7 * 24 * 3600;
export const REGISTER_PER_IP = 10; // số lần đăng ký tối đa mỗi IP; quá thì khóa 1 giờ
const REGISTER_LOCK = 3600;
const MAX_JSON_BYTES = 8 * 1024;
/**
 * Số vòng PBKDF2 trên máy chủ cho tài khoản mới. authKey gửi lên đã là đầu ra Argon2id (32 byte) nên không cần
 * nhiều vòng; 100000 vòng (mức cũ) tốn hơn 10 ms CPU, vượt giới hạn gói miễn phí của Cloudflare Workers.
 * Tài khoản cũ được băm lại với số vòng này ở lần đăng nhập đúng kế tiếp.
 */
export const KDF_ITERATIONS = 5000;
const MAX_FAILURES_IP = 5; // sai mật khẩu hoặc mã mời liên tiếp, theo IP
const MAX_FAILURES_USER = 20; // theo tài khoản: ngưỡng cao để người lạ khó khóa tài khoản của bạn
/** Khóa tối đa theo IP: 15 phút. */
const LOCK_MAX = 900;
/**
 * Khóa tối đa theo tài khoản: 1 phút. Kẻ phá không giữ được tài khoản bị khóa lâu;
 * chỉ vẫn còn tác dụng làm chậm việc dò mật khẩu từ nhiều IP.
 */
const ACCOUNT_LOCK_MAX = 60;
const ATTEMPT_TTL = 24 * 3600; // dòng đếm lần sai không cập nhật quá lâu thì bị dọn
const USERNAME_RE = /^[a-z0-9][a-z0-9._-]{2,31}$/;
/** Tên tạo mới phải dài ít nhất chừng này. Đăng nhập vẫn nhận tên từ 3 ký tự: tài khoản tạo trước đó không bị khóa ngoài. */
export const NEW_USERNAME_MIN = 6;
/** Byte ngẫu nhiên của salt PBKDF2 và của refresh token. */
const SALT_BYTES = 16;
const REFRESH_TOKEN_BYTES = 32;
/** authKey (đầu ra Argon2id phía client) và hash PBKDF2-SHA256 lưu trên máy chủ. */
const KEY_BYTES = 32;
/** Khóa tạm ở lần vượt ngưỡng đầu tiên (giây), rồi gấp đôi mỗi lần. */
const LOCK_BASE = 30;
const DEFAULT_DEVICE_NAME = 'Thiết bị';
/** Độ dài tối đa (ký tự) của các trường chuỗi trong yêu cầu. */
const MAX_LEN = { id: 64, authKey: 100, deviceName: 80, token: 200, termsVersion: 20, ip: 100 } as const;
/** Phần dư cho các trường JSON khác ngoài phần dữ liệu chính khi giới hạn cỡ yêu cầu. */
const JSON_OVERHEAD = 1024;
/** Khóa đếm lần sai (bảng attempts). IPv6 gom theo /64. */
const attemptKey = {
  ip: (ip: string) => `ip:${ipKey(ip)}`,
  login: (username: string) => `login:${username}`,
  register: (ip: string) => `reg:${ipKey(ip)}`,
  // Khôi phục và đặt lại có bộ đếm riêng: dò các mã này không làm khóa việc đăng nhập bằng mật khẩu.
  recoverIp: (ip: string) => `recover:ip:${ipKey(ip)}`,
  recoverUser: (username: string) => `recover:user:${username}`,
  resetIp: (ip: string) => `reset:ip:${ipKey(ip)}`,
  resetUser: (username: string) => `reset:user:${username}`,
};
const isAccountKey = (key: string) => [attemptKey.login(''), attemptKey.recoverUser(''), attemptKey.resetUser('')].some((p) => key.startsWith(p));

/** Chuẩn hóa tên đăng nhập; null nếu không hợp lệ (3 đến 32 ký tự: chữ thường, số, dấu chấm, gạch dưới, gạch ngang). */
export function normalizeUsername(v: unknown): string | null {
  if (typeof v !== 'string') return null;
  const u = v.trim().toLowerCase();
  return USERNAME_RE.test(u) ? u : null;
}

/** Địa chỉ IPv6 gom theo /64 (một người dùng có cả dải rất lớn); IPv4 giữ nguyên. */
function ipKey(ip: string): string {
  if (!ip.includes(':')) return ip;
  const full = ip.split('::')[0].split(':');
  return full.slice(0, 4).join(':');
}

/**
 * IP thật của người gửi, lấy từ header do Cloudflare đặt (client không tự đặt được).
 * Trả null nếu thiếu: không đoán và không gom mọi người vào một khóa chung.
 */
function clientIp(req: Request): string | null {
  const ip = req.headers.get('cf-connecting-ip');
  return ip && ip.length > 0 && ip.length <= MAX_LEN.ip ? ip : null;
}

const noClientIp = () => err(500, ErrorCode.misconfigured, 'Máy chủ không xác định được IP của yêu cầu. Cần chạy sau Cloudflare, hoặc proxy phải đặt header cf-connecting-ip.');

function json(status: number, body: unknown, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store', ...headers } });
}

const err = (status: number, code: ErrorCode, message: string, extra: Record<string, unknown> = {}) => json(status, { error: code, message, ...extra });

async function readJson(req: Request, maxBytes = MAX_JSON_BYTES): Promise<Record<string, unknown> | null> {
  // Từ chối sớm theo content-length, không đọc cả thân yêu cầu lớn vào bộ nhớ.
  if (Number(req.headers.get('content-length') ?? '0') > maxBytes) return null;
  const buf = new Uint8Array(await req.arrayBuffer());
  if (buf.length > maxBytes) return null;
  try {
    const v = JSON.parse(new TextDecoder().decode(buf));
    return v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

const str = (v: unknown, max = 200): string | null => (typeof v === 'string' && v.length > 0 && v.length <= max ? v : null);

/** Chuỗi base64 thành byte; null nếu không phải chuỗi hoặc base64 hỏng. */
function parseBlob(v: unknown): Uint8Array | null {
  if (typeof v !== 'string') return null;
  try {
    return fromBase64(v);
  } catch {
    return null;
  }
}

/** Header kho gửi lên: đối tượng có `vaultId` và `keyslots`, đủ nhỏ. Trả về chuỗi JSON để lưu, null nếu sai. */
function parseHeader(v: unknown): { vaultId: string; json: string } | null {
  if (!v || typeof v !== 'object' || Array.isArray(v)) return null;
  const h = v as Record<string, unknown>;
  const vaultId = str(h.vaultId, MAX_LEN.id);
  if (!vaultId || !RECORD_ID_RE.test(vaultId) || !Array.isArray(h.keyslots) || h.keyslots.length === 0) return null;
  const json = JSON.stringify(h);
  return utf8(json).length <= MAX_HEADER_BYTES ? { vaultId, json } : null;
}

const sortKeys = (v: unknown): unknown => {
  if (Array.isArray(v)) return v.map(sortKeys);
  if (v && typeof v === 'object') return Object.fromEntries(Object.keys(v).sort().map((k) => [k, sortKeys((v as Record<string, unknown>)[k])]));
  return v;
};

/** Các khe mã khôi phục trong header (chuỗi JSON), ở dạng không phụ thuộc thứ tự: để biết chúng có đổi không. */
function recoverySlots(headerJson: string): string {
  const slots = (JSON.parse(headerJson) as { keyslots?: ({ type?: unknown } | null)[] }).keyslots ?? [];
  return JSON.stringify(
    slots
      .filter((s) => s?.type === 'recovery')
      .map((s) => JSON.stringify(sortKeys(s)))
      .sort(),
  );
}

/** authKey dạng base64 của đúng 32 byte; null nếu sai. */
function parseKey(v: unknown): Uint8Array | null {
  const k = parseBlob(str(v, MAX_LEN.authKey));
  return k && k.length === KEY_BYTES ? k : null;
}

export function createHandler(deps: Deps): (req: Request) => Promise<Response> {
  const { store, config } = deps;
  const now = deps.now ?? (() => Math.floor(Date.now() / 1000));
  const secret = utf8(config.tokenSecret);
  const registerCode = config.registerCode ?? '';
  const maxUsers = config.maxUsers && config.maxUsers > 0 ? config.maxUsers : DEFAULT_MAX_USERS;
  const resetDelay = config.resetDelay !== undefined && config.resetDelay >= 0 ? config.resetDelay : RESET_DELAY;

  // ---------- Giới hạn tốc độ ----------

  async function recordFailure(key: string, max: number): Promise<void> {
    // Đếm nguyên tử trong một câu lệnh: gửi song song nhiều yêu cầu cũng không lách được giới hạn.
    const count = await store.bumpFailure(key, now());
    // Dòng mới: tiện thể dọn các dòng cũ (chỉ chạy khi bảng có thể lớn thêm).
    if (count === 1) await store.purgeAttempts(now() - ATTEMPT_TTL);
    // Từ lần thứ `max`: khóa LOCK_BASE giây, rồi gấp đôi mỗi lần, tối đa 15 phút.
    // Khóa theo tài khoản tối đa ACCOUNT_LOCK_MAX giây, theo IP tối đa LOCK_MAX giây.
    const cap = isAccountKey(key) ? ACCOUNT_LOCK_MAX : LOCK_MAX;
    if (count >= max) await store.lockUntil(key, now() + Math.min(cap, LOCK_BASE * 2 ** (count - max)));
  }

  /** Đọc mọi bộ đếm trong một truy vấn. `stored`: những khóa đang có dòng (chỉ cần xóa chúng khi đăng nhập đúng). */
  async function checkLocks(keys: string[]): Promise<{ locked: Response | null; stored: string[] }> {
    const found = await store.getAttempts(keys);
    const t = now();
    for (const k of keys) {
      const wait = (found.get(k)?.lockedUntil ?? 0) - t;
      if (wait > 0) return { locked: err(429, ErrorCode.locked, `Quá nhiều lần thử. Thử lại sau ${wait} giây.`, { retryAfter: wait }), stored: [] };
    }
    return { locked: null, stored: [...found.keys()] };
  }

  // ---------- Phát token ----------

  async function issueSession(user: User, deviceName: string, existing?: Device): Promise<Response> {
    const refresh = toB64url(randomBytes(REFRESH_TOKEN_BYTES));
    const refreshHash = toHex(await sha256(utf8(refresh)));
    const t = now();
    let deviceId: string;
    if (existing) {
      deviceId = existing.id;
      // Giữ hash của token vừa bị thay để phát hiện khi có người dùng lại nó (xem refresh()).
      await store.updateDevice(existing.id, { refreshHash, lastSeen: t, expiresAt: t + REFRESH_TTL, prevRefreshHash: existing.refreshHash, rotatedAt: t });
    } else {
      await store.purgeDeadDevices(user.id, t);
      // Giới hạn số thiết bị: gỡ thiết bị lâu không dùng nhất để không phình bảng.
      const active = await store.devicesOf(user.id);
      if (active.length >= MAX_DEVICES) {
        const oldest = [...active].sort((a, b) => a.lastSeen - b.lastSeen)[0];
        await store.updateDevice(oldest.id, { revoked: true });
      }
      deviceId = randomId();
      await store.createDevice({ id: deviceId, userId: user.id, name: deviceName, refreshHash, createdAt: t, lastSeen: t, expiresAt: t + REFRESH_TTL, revoked: false });
    }
    const accessToken = await signAccess(secret, { sub: user.id, dev: deviceId, exp: t + ACCESS_TTL });
    return json(200, { accessToken, refreshToken: refresh, expiresIn: ACCESS_TTL, deviceId, accountId: user.id, username: user.username });
  }

  async function authenticate(req: Request): Promise<{ user: User; device: Device } | Response> {
    const h = req.headers.get('authorization') ?? '';
    if (!h.startsWith('Bearer ')) return err(401, ErrorCode.unauthorized, 'Thiếu token');
    const claims = await verifyAccess(secret, h.slice(7), now());
    if (!claims) return err(401, ErrorCode.unauthorized, 'Token không hợp lệ hoặc đã hết hạn');
    // Kiểm tra thiết bị mỗi lần: thu hồi có hiệu lực ngay, không phải chờ token hết hạn.
    const found = await store.deviceWithUser(claims.dev);
    if (!found || found.device.revoked || found.device.userId !== claims.sub) return err(401, ErrorCode.revoked, 'Thiết bị đã bị gỡ');
    return found;
  }

  // ---------- Kiểm tra authKey ----------

  /** So authKey với tài khoản. Luôn chạy PBKDF2 (kể cả khi không có tài khoản) để thời gian phản hồi không lộ tên có tồn tại. */
  async function checkKey(user: User | null, key: Uint8Array | null): Promise<boolean> {
    const salt = user?.salt ?? randomBytes(SALT_BYTES);
    const hash = await pbkdf2(key ?? new Uint8Array(KEY_BYTES), salt, user?.kdfIter ?? KDF_ITERATIONS);
    return !!user && !!key && user.pwHash.length === KEY_BYTES && timingSafeEqual(hash, user.pwHash);
  }

  async function setKey(user: User, key: Uint8Array): Promise<void> {
    const p = await passwordUpdate(key);
    await store.setPassword(user.id, p.salt, p.pwHash, p.kdfIter);
  }

  async function makeVerifier(key: Uint8Array): Promise<Verifier> {
    const salt = randomBytes(SALT_BYTES);
    return { salt, hash: await pbkdf2(key, salt, KDF_ITERATIONS), iter: KDF_ITERATIONS };
  }

  async function passwordUpdate(key: Uint8Array): Promise<PasswordUpdate> {
    const v = await makeVerifier(key);
    return { salt: v.salt, pwHash: v.hash, kdfIter: v.iter };
  }

  /** Như [checkKey]: luôn chạy PBKDF2, kể cả khi chưa có mã kiểm tra. */
  async function checkVerifier(v: Verifier | null | undefined, key: Uint8Array | null): Promise<boolean> {
    const hash = await pbkdf2(key ?? new Uint8Array(KEY_BYTES), v?.salt ?? randomBytes(SALT_BYTES), v?.iter ?? KDF_ITERATIONS);
    return !!v && !!key && v.hash.length === KEY_BYTES && timingSafeEqual(hash, v.hash);
  }

  /** Ai đó vừa chứng minh biết mật khẩu: yêu cầu đặt lại đang chờ không còn cần, hoặc không phải của chủ tài khoản. */
  async function dropPendingReset(user: User): Promise<void> {
    if (!user.pendingReset) return;
    await store.clearReset(user.id);
    user.pendingReset = null;
  }

  /**
   * Xác nhận lại mật khẩu cho thao tác nhạy cảm (đổi mật khẩu, xóa tài khoản) dù đã có token:
   * token bị lộ không đủ để chiếm hay xóa tài khoản. Sai bị đếm và khóa như đăng nhập.
   */
  async function reauth(req: Request, user: User, authKey: unknown): Promise<Response | null> {
    const ip = clientIp(req);
    if (!ip) return noClientIp();
    const checks: [string, number][] = [
      [attemptKey.ip(ip), MAX_FAILURES_IP],
      [attemptKey.login(user.username), MAX_FAILURES_USER],
    ];
    const { locked, stored } = await checkLocks(checks.map(([k]) => k));
    if (locked) return locked;
    if (!(await checkKey(user, parseKey(authKey)))) {
      for (const [k, max] of checks) await recordFailure(k, max);
      return err(403, ErrorCode.wrongPassword, 'Mật khẩu hiện tại không đúng');
    }
    await store.clearAttempts(stored);
    await dropPendingReset(user);
    return null;
  }

  // ---------- Các route ----------

  async function register(req: Request): Promise<Response> {
    const rawIp = clientIp(req);
    if (!rawIp) return noClientIp();
    const body = await readJson(req);
    const rawName = str(body?.username);
    const authKey = str(body?.authKey, MAX_LEN.authKey);
    if (!rawName || !authKey) return err(400, ErrorCode.badRequest, 'Thiếu tên đăng nhập hoặc authKey');
    const username = normalizeUsername(rawName);
    if (!username || username.length < NEW_USERNAME_MIN) return err(400, ErrorCode.badUsername, 'Tên đăng nhập mới gồm 6 đến 32 ký tự: chữ thường, số, dấu chấm, gạch dưới hoặc gạch ngang');
    const key = parseKey(authKey);
    if (!key) return err(400, ErrorCode.badRequest, 'authKey phải là base64 của 32 byte');
    if (str(body?.termsVersion, MAX_LEN.termsVersion) !== TERMS_VERSION) return err(400, ErrorCode.termsRequired, 'Cần đồng ý Điều khoản và Chính sách quyền riêng tư (phiên bản hiện hành)');

    const ip = ipKey(rawIp);
    // Mỗi IP chỉ được đăng ký một số lần: chặn người lạ tạo hàng loạt tài khoản.
    const regKey = attemptKey.register(ip);
    const regLocked = (await checkLocks([regKey])).locked;
    if (regLocked) return regLocked;
    const tries = await store.bumpFailure(regKey, now());
    if (tries === 1) await store.purgeAttempts(now() - ATTEMPT_TTL);
    if (tries > REGISTER_PER_IP) {
      await store.lockUntil(regKey, now() + REGISTER_LOCK);
      return err(429, ErrorCode.locked, `Đăng ký quá nhiều lần từ địa chỉ này. Thử lại sau ${REGISTER_LOCK} giây.`, { retryAfter: REGISTER_LOCK });
    }

    // Có đặt mã mời thì bắt buộc phải đúng; sai nhiều lần bị khóa theo IP.
    if (registerCode) {
      const ipk = attemptKey.ip(ip);
      const { locked } = await checkLocks([ipk]);
      if (locked) return locked;
      const given = str(body?.registerCode, MAX_LEN.token);
      const codeOk = registerCode.length >= MIN_REGISTER_CODE && !!given && timingSafeEqual(await sha256(utf8(given)), await sha256(utf8(registerCode)));
      if (!codeOk) {
        await recordFailure(ipk, MAX_FAILURES_IP);
        return err(403, ErrorCode.forbidden, 'Mã mời không đúng, hoặc máy chủ đang đóng đăng ký');
      }
    }

    if ((await store.countUsers()) >= maxUsers) return err(403, ErrorCode.full, 'Máy chủ đã đủ số tài khoản cho phép');

    // Tùy chọn: bật khôi phục bằng recovery key ngay khi tạo tài khoản.
    const wantsRecovery = body?.recoveryAuthKey !== undefined;
    const recoveryKey = parseKey(body?.recoveryAuthKey);
    if (wantsRecovery && !recoveryKey) return err(400, ErrorCode.badRequest, 'recoveryAuthKey phải là base64 của 32 byte');

    const salt = randomBytes(SALT_BYTES);
    const user: User = { id: randomId(), username, salt, pwHash: await pbkdf2(key, salt, KDF_ITERATIONS), kdfIter: KDF_ITERATIONS, createdAt: now(), termsVersion: TERMS_VERSION, termsAt: now() };
    if (!(await store.createUser(user))) return err(409, ErrorCode.exists, 'Tên đăng nhập đã được dùng');
    if (recoveryKey) await store.setRecovery(user.id, await makeVerifier(recoveryKey));
    return issueSession(user, str(body?.deviceName, MAX_LEN.deviceName) ?? DEFAULT_DEVICE_NAME);
  }

  async function login(req: Request): Promise<Response> {
    const rawIp = clientIp(req);
    if (!rawIp) return noClientIp();
    const body = await readJson(req);
    const rawName = str(body?.username);
    const authKey = str(body?.authKey, MAX_LEN.authKey);
    if (!rawName || !authKey) return err(400, ErrorCode.badRequest, 'Thiếu tên đăng nhập hoặc authKey');
    const username = normalizeUsername(rawName);
    const ip = ipKey(rawIp);
    const user = username ? await store.userByUsername(username) : null;
    // Khóa theo tài khoản chỉ khi tài khoản có thật: tên tùy ý của kẻ tấn công không tạo thêm dòng trong bảng.
    const checks: [string, number][] = [[attemptKey.ip(ip), MAX_FAILURES_IP]];
    if (user) checks.push([attemptKey.login(user.username), MAX_FAILURES_USER]);
    const { locked, stored } = await checkLocks(checks.map(([k]) => k));
    if (locked) return locked;

    const key = parseKey(authKey);
    const ok = await checkKey(user, key);
    if (!ok || !user || !key) {
      for (const [k, max] of checks) await recordFailure(k, max);
      return err(401, ErrorCode.invalidCredentials, 'Tên đăng nhập hoặc mật khẩu không đúng');
    }
    await store.clearAttempts(stored);
    await dropPendingReset(user);
    // Tài khoản tạo với số vòng cũ: băm lại ngay lúc biết authKey đúng.
    if (user.kdfIter !== KDF_ITERATIONS) await setKey(user, key);
    return issueSession(user, str(body?.deviceName, MAX_LEN.deviceName) ?? DEFAULT_DEVICE_NAME);
  }

  async function refresh(req: Request): Promise<Response> {
    const body = await readJson(req);
    const token = str(body?.refreshToken, MAX_LEN.token);
    if (!token) return err(400, ErrorCode.badRequest, 'Thiếu refreshToken');
    const hash = toHex(await sha256(utf8(token)));
    let device = await store.deviceByRefreshHash(hash);
    if (!device) {
      // Token này đã được thay bằng token mới trước đó.
      const stale = await store.deviceByPrevRefreshHash(hash);
      if (!stale || stale.revoked) return err(401, ErrorCode.invalidRefresh, 'Refresh token không hợp lệ hoặc đã hết hạn');
      if (now() - (stale.rotatedAt ?? 0) > REFRESH_REUSE_GRACE) {
        // Dùng lại lâu sau khi đã bị thay (bị đánh cắp): gỡ thiết bị để buộc đăng nhập lại.
        await store.updateDevice(stale.id, { revoked: true });
        return err(401, ErrorCode.invalidRefresh, 'Refresh token không hợp lệ hoặc đã hết hạn');
      }
      // Vừa bị thay (máy gửi lại vì mất phản hồi, hoặc làm mới song song): cấp tiếp. Lần xoay này đẩy token cũ ra
      // khỏi `prevRefreshHash`, nên nó không dùng lại được lần nữa.
      device = stale;
    }
    // Hết hạn tuyệt đối: tính từ lúc đăng nhập, không gia hạn mãi bằng cách xoay vòng.
    if (device.revoked || device.expiresAt <= now() || device.createdAt + REFRESH_TTL <= now()) {
      await store.updateDevice(device.id, { revoked: true });
      return err(401, ErrorCode.invalidRefresh, 'Refresh token không hợp lệ hoặc đã hết hạn');
    }
    const user = await store.userById(device.userId);
    if (!user) return err(401, ErrorCode.invalidRefresh, 'Tài khoản không còn hợp lệ');
    // Xoay vòng: token cũ không dùng lại được (và bị phát hiện nếu dùng lại).
    return issueSession(user, device.name, device);
  }

  // ---------- Kho (đồng bộ theo từng mục, docs/technical/sync.md) ----------

  const noVault = () => err(404, ErrorCode.noVault, 'Chưa có kho trên máy chủ');
  const noContent = () => new Response(null, { status: 204 });

  async function getVault({ user }: Ctx): Promise<Response> {
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    return json(200, { vaultId: v.vaultId, header: JSON.parse(v.header), headerVersion: v.headerVersion, keyEpoch: v.keyEpoch, seq: v.seq });
  }

  async function createVault({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req, MAX_HEADER_BYTES + JSON_OVERHEAD);
    const h = parseHeader(body?.header);
    if (!h) return err(400, ErrorCode.badRequest, 'Header kho không hợp lệ');
    if (!(await store.createVaultMeta(user.id, h.vaultId, h.json))) return err(409, ErrorCode.conflict, 'Tài khoản đã có kho');
    return json(200, { headerVersion: 1, keyEpoch: 1, seq: 0 });
  }

  async function replaceHeader({ req, user }: Ctx): Promise<Response> {
    const ifMatch = req.headers.get('if-match');
    if (!ifMatch || !/^"h\d+"$/.test(ifMatch)) return err(428, ErrorCode.preconditionRequired, 'Cần If-Match');
    const body = await readJson(req, MAX_HEADER_BYTES + JSON_OVERHEAD);
    const h = parseHeader(body?.header);
    if (!h) return err(400, ErrorCode.badRequest, 'Header kho không hợp lệ');
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    if (v.vaultId !== h.vaultId) return err(400, ErrorCode.badRequest, 'Header thuộc kho khác');
    const expected = Number(ifMatch.slice(2, -1));
    // Mã kiểm tra recovery không được lệch với kho, kể cả khi app bản cũ đổi mã khôi phục.
    const dropRecovery = !!user.recovery && recoverySlots(v.header) !== recoverySlots(h.json);
    if (!(await store.updateVaultHeader(user.id, expected, h.json, dropRecovery))) return err(409, ErrorCode.conflict, 'Header đã bị thay đổi ở nơi khác');
    return json(200, { headerVersion: expected + 1 });
  }

  async function changesSince({ url, user, device }: Ctx): Promise<Response> {
    const since = Number(url.searchParams.get('since') ?? '0');
    const asked = Number(url.searchParams.get('limit') ?? String(PAGE_RECORDS));
    if (!Number.isSafeInteger(since) || since < 0 || !Number.isSafeInteger(asked) || asked < 1) return err(400, ErrorCode.badRequest, 'since hoặc limit không hợp lệ');
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    const limit = Math.min(asked, PAGE_RECORDS);
    // Lấy dư một dòng để biết còn trang sau không.
    const rows = await store.changesSince(user.id, since, limit + 1);
    const page: typeof rows = [];
    let size = 0;
    for (const r of rows.slice(0, limit)) {
      if (page.length > 0 && size + r.blob.length > PAGE_BYTES) break;
      page.push(r);
      size += r.blob.length;
    }
    return json(200, {
      records: page.map((r) => ({ id: r.id, rev: r.rev, seq: r.seq, blob: toBase64(r.blob) })),
      next: page.length > 0 ? page[page.length - 1].seq : since,
      more: page.length < rows.length,
      headerVersion: v.headerVersion,
      keyEpoch: v.keyEpoch,
      // Mọi thiết bị đang đồng bộ đều biết có yêu cầu đặt lại mật khẩu, để chủ tài khoản kịp hủy.
      resetPending: await pendingInfo(user, device),
    });
  }

  async function writeRecords({ req, user }: Ctx): Promise<Response> {
    // base64 dài hơn dữ liệu khoảng 4/3, cộng phần JSON bao quanh.
    const body = await readJson(req, Math.ceil((MAX_CHANGES_BYTES * 4) / 3) + 8 * JSON_OVERHEAD);
    if (!body) return err(413, ErrorCode.tooLarge, 'Yêu cầu quá lớn hoặc không phải JSON');
    const parsed = parseChanges(body);
    if (parsed instanceof Response) return parsed;
    const { keyEpoch, changes, ids, total } = parsed;
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    if (v.keyEpoch !== keyEpoch) return err(409, ErrorCode.keyEpoch, 'Kho đã đổi khóa. Mở lại kho rồi đồng bộ.');
    const used = await store.usage(user.id, ids);
    if (used.count - used.matched + changes.length > MAX_RECORDS || used.bytes - used.matchedBytes + total > MAX_ACCOUNT_BYTES) {
      return err(413, ErrorCode.quota, 'Kho vượt quá dung lượng cho phép trên máy chủ');
    }
    return json(200, { results: await store.writeRecords(user.id, v.keyEpoch, changes, now()) });
  }

  async function listUnlockEvents({ user }: Ctx): Promise<Response> {
    const events = await store.unlockEvents(user.id, MAX_UNLOCK_EVENTS);
    return json(200, { events: events.map((e) => ({ id: e.id, createdAt: e.createdAt, blob: toBase64(e.blob) })) });
  }

  /** Chỉ thêm. Gửi lại cùng id (mất mạng giữa chừng) không tạo dòng trùng và không sửa dòng đã có. */
  async function addUnlockEvents({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req, MAX_UNLOCK_PUSH * (Math.ceil((MAX_UNLOCK_BYTES * 4) / 3) + 128));
    if (!body) return err(413, ErrorCode.tooLarge, 'Yêu cầu quá lớn hoặc không phải JSON');
    const events = parseUnlockEvents(body);
    if (events instanceof Response) return events;
    await store.addUnlockEvents(user.id, events, now(), MAX_UNLOCK_EVENTS);
    return noContent();
  }

  // ---------- Tài khoản và thiết bị ----------

  async function logout({ device }: Ctx): Promise<Response> {
    await store.updateDevice(device.id, { revoked: true });
    return noContent();
  }

  /** Đổi mật khẩu: {authKey: hiện tại, newAuthKey}. Gỡ các thiết bị khác (phải đăng nhập lại bằng mật khẩu mới). */
  async function changePassword({ req, user, device }: Ctx): Promise<Response> {
    const body = await readJson(req);
    const next = parseKey(body?.newAuthKey);
    if (!next) return err(400, ErrorCode.badRequest, 'newAuthKey phải là base64 của 32 byte');
    const denied = await reauth(req, user, body?.authKey);
    if (denied) return denied;
    await setKey(user, next);
    await store.revokeDevicesExcept(user.id, device.id);
    return noContent();
  }

  /** Xóa hẳn tài khoản, kho và mọi thiết bị: {authKey}. Không hoàn tác được. */
  async function deleteAccount({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req);
    const denied = await reauth(req, user, body?.authKey);
    if (denied) return denied;
    await store.deleteUser(user.id);
    await store.clearAttempts([attemptKey.login(user.username)]);
    return noContent();
  }

  async function listDevices({ user, device }: Ctx): Promise<Response> {
    const list = await store.devicesOf(user.id);
    return json(200, { devices: list.map((d) => ({ id: d.id, name: d.name, createdAt: d.createdAt, lastSeen: d.lastSeen, current: d.id === device.id })) });
  }

  async function revokeDevice({ user, param }: Ctx): Promise<Response> {
    const id = decodeURIComponent(param);
    const target = await store.deviceById(id);
    // Chỉ gỡ được thiết bị của chính mình; trả 404 chung để không lộ id của người khác.
    if (!target || target.userId !== user.id || target.revoked) return err(404, ErrorCode.notFound, 'Không thấy thiết bị');
    await store.updateDevice(id, { revoked: true });
    return noContent();
  }

  // ---------- Khôi phục bằng recovery key ----------

  async function recoveryStatus({ user }: Ctx): Promise<Response> {
    return json(200, { enabled: !!user.recovery });
  }

  /** {authKey, recoveryAuthKey, header?, headerVersion?}: bật, hoặc đổi mã cùng lúc với header mang khe recovery mới. */
  async function enableRecovery({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req, MAX_HEADER_BYTES + JSON_OVERHEAD);
    const key = parseKey(body?.recoveryAuthKey);
    if (!key) return err(400, ErrorCode.badRequest, 'recoveryAuthKey phải là base64 của 32 byte');
    const withHeader = body?.header !== undefined;
    const h = withHeader ? parseHeader(body?.header) : null;
    const expected = body?.headerVersion;
    if (withHeader && (!h || !Number.isSafeInteger(expected))) return err(400, ErrorCode.badRequest, 'Header kho không hợp lệ');
    const denied = await reauth(req, user, body?.authKey);
    if (denied) return denied;
    if (!h) {
      await store.setRecovery(user.id, await makeVerifier(key));
      return noContent();
    }
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    if (v.vaultId !== h.vaultId) return err(400, ErrorCode.badRequest, 'Header thuộc kho khác');
    if (!(await store.updateHeaderAndRecovery(user.id, expected as number, h.json, await makeVerifier(key)))) {
      return err(409, ErrorCode.conflict, 'Header đã bị thay đổi ở nơi khác');
    }
    return noContent();
  }

  async function disableRecovery({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req);
    const denied = await reauth(req, user, body?.authKey);
    if (denied) return denied;
    await store.setRecovery(user.id, null);
    return noContent();
  }

  const noRecovery = () => err(401, ErrorCode.invalidRecovery, 'Không xác nhận được tên đăng nhập và mã khôi phục');

  /**
   * Kiểm tra tên đăng nhập và mã dẫn xuất từ recovery key. Tài khoản không tồn tại, chưa bật khôi phục và mã sai cho
   * cùng một phản hồi.
   */
  async function proveRecovery(req: Request, body: Record<string, unknown> | null): Promise<User | Response> {
    const ip = clientIp(req);
    if (!ip) return noClientIp();
    const rawName = str(body?.username);
    if (!rawName || !str(body?.recoveryAuthKey, MAX_LEN.authKey)) return err(400, ErrorCode.badRequest, 'Thiếu tên đăng nhập hoặc mã khôi phục');
    const username = normalizeUsername(rawName);
    const user = username ? await store.userByUsername(username) : null;
    const checks: [string, number][] = [[attemptKey.recoverIp(ip), MAX_FAILURES_IP]];
    if (user) checks.push([attemptKey.recoverUser(user.username), MAX_FAILURES_USER]);
    const { locked, stored } = await checkLocks(checks.map(([k]) => k));
    if (locked) return locked;
    if (!(await checkVerifier(user?.recovery, parseKey(body?.recoveryAuthKey))) || !user) {
      for (const [k, max] of checks) await recordFailure(k, max);
      return noRecovery();
    }
    await store.clearAttempts(stored);
    return user;
  }

  async function recoverBegin(req: Request): Promise<Response> {
    const user = await proveRecovery(req, await readJson(req));
    if (user instanceof Response) return user;
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    return json(200, { vaultId: v.vaultId, header: JSON.parse(v.header), headerVersion: v.headerVersion });
  }

  async function recoverComplete(req: Request): Promise<Response> {
    const body = await readJson(req, MAX_HEADER_BYTES + 2 * JSON_OVERHEAD);
    const next = parseKey(body?.newAuthKey);
    const nextRecovery = parseKey(body?.newRecoveryAuthKey);
    const h = parseHeader(body?.header);
    const expected = body?.headerVersion;
    if (!next || !nextRecovery || !h || !Number.isSafeInteger(expected)) return err(400, ErrorCode.badRequest, 'Dữ liệu đặt lại không hợp lệ');
    const user = await proveRecovery(req, body);
    if (user instanceof Response) return user;
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    if (v.vaultId !== h.vaultId) return err(400, ErrorCode.badRequest, 'Header thuộc kho khác');
    const done = await store.completeRecovery(user.id, user.recovery!.hash, expected as number, h.json, await passwordUpdate(next), await makeVerifier(nextRecovery));
    if (!done) return err(409, ErrorCode.conflict, 'Header đã bị thay đổi ở nơi khác');
    await store.clearAttempts([attemptKey.login(user.username)]);
    return issueSession(user, str(body?.deviceName, MAX_LEN.deviceName) ?? DEFAULT_DEVICE_NAME);
  }

  // ---------- Đặt lại mật khẩu từ thiết bị còn mở được kho ----------

  /** Yêu cầu đang chờ còn hiệu lực: chưa quá hạn và thiết bị gửi nó chưa bị gỡ, đăng xuất hay hết phiên. */
  async function pendingInfo(user: User, current: Device) {
    const p = user.pendingReset;
    if (!p || now() >= p.readyAt + RESET_WINDOW) return null;
    const by = p.deviceId === current.id ? current : await store.deviceById(p.deviceId);
    if (!by || by.revoked || by.userId !== user.id || by.expiresAt <= now() || by.createdAt + REFRESH_TTL <= now()) return null;
    return { own: by.id === current.id, deviceName: by.name, requestedAt: p.requestedAt, readyAt: p.readyAt, expiresAt: p.readyAt + RESET_WINDOW };
  }

  /** Thiết bị có vault key của kho không. Đòi thêm điều này ngoài token: token bị lộ không đủ để chiếm tài khoản. */
  async function proveVault(req: Request, user: User, raw: unknown): Promise<Response | null> {
    const ip = clientIp(req);
    if (!ip) return noClientIp();
    if (!user.vaultReset) return err(409, ErrorCode.resetUnavailable, 'Tài khoản này chưa dùng được đặt lại từ thiết bị còn kho');
    const checks: [string, number][] = [
      [attemptKey.resetIp(ip), MAX_FAILURES_IP],
      [attemptKey.resetUser(user.username), MAX_FAILURES_USER],
    ];
    const { locked, stored } = await checkLocks(checks.map(([k]) => k));
    if (locked) return locked;
    if (!(await checkVerifier(user.vaultReset, parseKey(raw)))) {
      for (const [k, max] of checks) await recordFailure(k, max);
      return err(403, ErrorCode.invalidResetProof, 'Thiết bị này không chứng minh được đang giữ kho của tài khoản');
    }
    await store.clearAttempts(stored);
    return null;
  }

  async function resetStatus({ user, device }: Ctx): Promise<Response> {
    return json(200, { registered: !!user.vaultReset, off: !!user.resetOff, now: now(), pending: await pendingInfo(user, device) });
  }

  async function enableReset({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req);
    const key = parseKey(body?.resetAuthKey);
    if (!key) return err(400, ErrorCode.badRequest, 'resetAuthKey phải là base64 của 32 byte');
    const denied = await reauth(req, user, body?.authKey);
    if (denied) return denied;
    await store.setVaultReset(user.id, await makeVerifier(key), false);
    return noContent();
  }

  async function disableReset({ req, user }: Ctx): Promise<Response> {
    const body = await readJson(req);
    const denied = await reauth(req, user, body?.authKey);
    if (denied) return denied;
    await store.setVaultReset(user.id, null, true);
    return noContent();
  }

  async function requestReset({ req, user, device }: Ctx): Promise<Response> {
    const body = await readJson(req);
    const denied = await proveVault(req, user, body?.resetAuthKey);
    if (denied) return denied;
    const taken = () => err(409, ErrorCode.resetPending, 'Đang có yêu cầu đặt lại từ thiết bị khác');
    const live = await pendingInfo(user, device);
    // Gửi lại từ cùng thiết bị không dời thời điểm đã hẹn.
    if (live) return live.own ? json(200, { readyAt: live.readyAt, expiresAt: live.expiresAt, now: now() }) : taken();
    const t = now();
    const readyAt = t + resetDelay;
    if (device.createdAt + REFRESH_TTL <= readyAt) return err(409, ErrorCode.sessionTooShort, 'Phiên đăng nhập sẽ hết hạn trước khi hết thời gian chờ');
    if (!(await store.startReset(user.id, user.pendingReset?.deviceId ?? null, { deviceId: device.id, requestedAt: t, readyAt }))) return taken();
    return json(200, { readyAt, expiresAt: readyAt + RESET_WINDOW, now: t });
  }

  /** Hủy bằng mật khẩu (từ thiết bị bất kỳ), hoặc bằng chính thiết bị đã gửi yêu cầu. */
  async function cancelReset({ req, user, device }: Ctx): Promise<Response> {
    const body = await readJson(req);
    if (body?.authKey !== undefined) {
      const denied = await reauth(req, user, body.authKey);
      return denied ?? noContent();
    }
    const denied = await proveVault(req, user, body?.resetAuthKey);
    if (denied) return denied;
    if (user.pendingReset && user.pendingReset.deviceId !== device.id) return err(403, ErrorCode.forbidden, 'Cần mật khẩu để hủy yêu cầu của thiết bị khác');
    await store.clearReset(user.id);
    return noContent();
  }

  async function completeReset({ req, user, device }: Ctx): Promise<Response> {
    const body = await readJson(req, MAX_HEADER_BYTES + 2 * JSON_OVERHEAD);
    const next = parseKey(body?.newAuthKey);
    const h = parseHeader(body?.header);
    const expected = body?.headerVersion;
    if (!next || !h || !Number.isSafeInteger(expected)) return err(400, ErrorCode.badRequest, 'Dữ liệu đặt lại không hợp lệ');
    const denied = await proveVault(req, user, body?.resetAuthKey);
    if (denied) return denied;
    const live = await pendingInfo(user, device);
    if (!live?.own) return err(409, ErrorCode.noReset, 'Không có yêu cầu đặt lại còn hiệu lực của thiết bị này');
    if (now() < live.readyAt) return err(409, ErrorCode.resetNotReady, 'Chưa hết thời gian chờ', { readyAt: live.readyAt, now: now() });
    const v = await store.getVaultMeta(user.id);
    if (!v) return noVault();
    if (v.vaultId !== h.vaultId) return err(400, ErrorCode.badRequest, 'Header thuộc kho khác');
    const dropRecovery = !!user.recovery && recoverySlots(v.header) !== recoverySlots(h.json);
    const done = await store.completeReset(user.id, user.pendingReset!, expected as number, h.json, await passwordUpdate(next), dropRecovery);
    if (!done) return err(409, ErrorCode.conflict, 'Header đã bị thay đổi ở nơi khác');
    await store.clearAttempts([attemptKey.login(user.username)]);
    return noContent();
  }

  // ---------- Bảng route ----------

  async function home(req: Request): Promise<Response> {
    // Mở bằng trình duyệt thì chuyển tới bản web; app gọi kiểm tra máy chủ vẫn nhận JSON.
    if ((req.headers.get('accept') ?? '').includes('text/html')) return new Response(null, { status: 302, headers: { location: '/app/' } });
    return json(200, { ok: true, service: 'vankey' });
  }

  /** Không cần đăng nhập. */
  const publicRoutes: PublicRoute[] = [
    { method: 'GET', path: '/', run: home },
    { method: 'POST', path: '/auth/register', run: register },
    { method: 'POST', path: '/auth/login', run: login },
    { method: 'POST', path: '/auth/refresh', run: refresh },
    { method: 'POST', path: '/auth/recover/begin', run: recoverBegin },
    { method: 'POST', path: '/auth/recover/complete', run: recoverComplete },
  ];

  /**
   * Cần access token. Đường dẫn khớp thì xác thực trước rồi mới xét phương thức: không có token thì luôn là 401, không
   * lộ đường dẫn nào nhận phương thức nào. `path` kết thúc bằng `/` là tiền tố, phần còn lại thành `param`.
   */
  const userRoutes: UserRoute[] = [
    { method: 'POST', path: '/auth/logout', run: logout },
    { method: 'POST', path: '/auth/password', run: changePassword },
    { method: 'GET', path: '/auth/recovery', run: recoveryStatus },
    { method: 'PUT', path: '/auth/recovery', run: enableRecovery },
    { method: 'DELETE', path: '/auth/recovery', run: disableRecovery },
    { method: 'GET', path: '/auth/vault-reset', run: resetStatus },
    { method: 'PUT', path: '/auth/vault-reset', run: enableReset },
    { method: 'DELETE', path: '/auth/vault-reset', run: disableReset },
    { method: 'POST', path: '/auth/vault-reset/request', run: requestReset },
    { method: 'POST', path: '/auth/vault-reset/cancel', run: cancelReset },
    { method: 'POST', path: '/auth/vault-reset/complete', run: completeReset },
    { method: 'DELETE', path: '/account', run: deleteAccount },
    { method: 'GET', path: '/devices', run: listDevices },
    { method: 'DELETE', path: '/devices/', run: revokeDevice },
    { method: 'GET', path: '/v2/vault', run: getVault },
    { method: 'POST', path: '/v2/vault', run: createVault },
    { method: 'PUT', path: '/v2/vault/header', run: replaceHeader },
    { method: 'GET', path: '/v2/changes', run: changesSince },
    { method: 'POST', path: '/v2/records', run: writeRecords },
    { method: 'GET', path: '/v2/unlock-events', run: listUnlockEvents },
    { method: 'POST', path: '/v2/unlock-events', run: addUnlockEvents },
    // Đường dẫn của kiểu đồng bộ cũ (cả kho một file). Không trả dữ liệu: app cũ sẽ tưởng đó là bản mới nhất.
    { method: '*', path: '/vault', run: async () => err(426, ErrorCode.upgradeRequired, 'Máy chủ đã đổi cách đồng bộ. Hãy cập nhật VanKey.') },
  ];

  /** Mọi đường dẫn bắt đầu bằng `/v2/` đều cần đăng nhập, kể cả đường dẫn chưa có (trả 404 sau khi xác thực). */
  const needsAuth = (path: string) => path.startsWith('/v2/') || userRoutes.some((r) => matchPath(r.path, path) !== null);

  return async function handle(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const path = url.pathname.replace(/\/+$/, '') || '/';
    const m = req.method.toUpperCase();
    try {
      const open = publicRoutes.find((r) => r.method === m && r.path === path);
      if (open) return await open.run(req);

      if (needsAuth(path)) {
        const a = await authenticate(req);
        if (a instanceof Response) return a;
        for (const r of userRoutes) {
          const param = matchPath(r.path, path);
          if (param !== null && (r.method === '*' || r.method === m)) return await r.run({ req, url, param, ...a });
        }
      }

      return err(404, ErrorCode.notFound, 'Không có đường dẫn này');
    } catch (e) {
      // Không bao giờ trả chi tiết lỗi nội bộ ra ngoài.
      console.error('lỗi xử lý', e instanceof Error ? e.message : 'unknown');
      return err(500, ErrorCode.internal, 'Lỗi máy chủ');
    }
  };
}

// ---------- Kiểu và hàm thuần dùng cho route ----------

/** Yêu cầu của người đã đăng nhập. `param`: phần đường dẫn sau tiền tố (route có `path` kết thúc bằng `/`). */
interface Ctx {
  req: Request;
  url: URL;
  user: User;
  device: Device;
  param: string;
}

interface PublicRoute {
  method: string;
  path: string;
  run: (req: Request) => Promise<Response>;
}

interface UserRoute {
  /** `*` = mọi phương thức. */
  method: string;
  path: string;
  run: (ctx: Ctx) => Promise<Response>;
}

/** `''` nếu khớp đúng; phần còn lại nếu `pattern` là tiền tố (kết thúc bằng `/`) và còn gì sau nó; `null` nếu không khớp. */
export function matchPath(pattern: string, path: string): string | null {
  if (!pattern.endsWith('/')) return pattern === path ? '' : null;
  return path.startsWith(pattern) && path.length > pattern.length ? path.slice(pattern.length) : null;
}

/** Kiểm tra thân yêu cầu ghi mục: keyEpoch và 1..MAX_CHANGES thay đổi hợp lệ, không trùng id, trong giới hạn kích thước. */
export function parseChanges(body: Record<string, unknown>): { keyEpoch: number; changes: RecordChange[]; ids: string[]; total: number } | Response {
  const keyEpoch = body.keyEpoch;
  const list = body.changes;
  if (!Number.isSafeInteger(keyEpoch) || !Array.isArray(list) || list.length === 0 || list.length > MAX_CHANGES) {
    return err(400, ErrorCode.badRequest, `Cần keyEpoch và từ 1 đến ${MAX_CHANGES} thay đổi`);
  }
  const changes: RecordChange[] = [];
  const ids = new Set<string>();
  let total = 0;
  for (const c of list as (Record<string, unknown> | null)[]) {
    const id = str(c?.id, MAX_LEN.id);
    const expectedRev = c?.expectedRev;
    const blob = parseBlob(c?.blob);
    if (!id || !RECORD_ID_RE.test(id) || ids.has(id) || !Number.isSafeInteger(expectedRev) || (expectedRev as number) < 0 || !blob || blob.length < MIN_RECORD_BYTES) {
      return err(400, ErrorCode.badRequest, 'Thay đổi không hợp lệ');
    }
    total += blob.length;
    if (blob.length > MAX_RECORD_BYTES || total > MAX_CHANGES_BYTES) return err(413, ErrorCode.tooLarge, 'Mục quá lớn');
    ids.add(id);
    changes.push({ id, expectedRev: expectedRev as number, blob });
  }
  return { keyEpoch: keyEpoch as number, changes, ids: [...ids], total };
}

/** Kiểm tra thân yêu cầu gửi lịch sử mở khóa: 1..MAX_UNLOCK_PUSH sự kiện có id hợp lệ và blob trong giới hạn. */
export function parseUnlockEvents(body: Record<string, unknown>): { id: string; blob: Uint8Array }[] | Response {
  const list = body.events;
  if (!Array.isArray(list) || list.length === 0 || list.length > MAX_UNLOCK_PUSH) return err(400, ErrorCode.badRequest, `Cần từ 1 đến ${MAX_UNLOCK_PUSH} sự kiện`);
  const events: { id: string; blob: Uint8Array }[] = [];
  for (const e of list as (Record<string, unknown> | null)[]) {
    const id = str(e?.id, MAX_LEN.id);
    const blob = parseBlob(e?.blob);
    if (!id || !RECORD_ID_RE.test(id) || !blob || blob.length < MIN_RECORD_BYTES) return err(400, ErrorCode.badRequest, 'Sự kiện không hợp lệ');
    if (blob.length > MAX_UNLOCK_BYTES) return err(413, ErrorCode.tooLarge, 'Sự kiện quá lớn');
    events.push({ id, blob });
  }
  return events;
}
