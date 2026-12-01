import type { Attempt, Device, PasswordUpdate, PendingReset, RecordChange, Store, UnlockEvent, Usage, User, VaultMeta, VaultRecord, Verifier, WriteResult } from './store.ts';
import { LEGACY_KDF_ITERATIONS } from './util.ts';

// Phần tối thiểu của D1 mà ta dùng (tránh phụ thuộc gói kiểu của Cloudflare).
interface D1Result<T> {
  results?: T[];
  meta?: { changes?: number };
}
interface D1Statement {
  bind(...values: unknown[]): D1Statement;
  first<T = Record<string, unknown>>(): Promise<T | null>;
  all<T = Record<string, unknown>>(): Promise<D1Result<T>>;
  run(): Promise<D1Result<unknown>>;
}
export interface D1Like {
  prepare(sql: string): D1Statement;
  /** Chạy lần lượt các câu lệnh trong một giao dịch. */
  batch(statements: D1Statement[]): Promise<D1Result<unknown>[]>;
}

type Row = Record<string, unknown>;

/** Điều kiện "header của tài khoản đang ở đúng phiên bản"; gắn hai tham số: userId, phiên bản. */
const AT_VERSION = 'EXISTS (SELECT 1 FROM vault_meta WHERE user_id = ? AND header_version = ?)';

function bytes(v: unknown): Uint8Array | null {
  if (v == null) return null;
  if (v instanceof Uint8Array) return v;
  if (v instanceof ArrayBuffer) return new Uint8Array(v);
  if (Array.isArray(v)) return new Uint8Array(v as number[]); // D1 trả BLOB dạng mảng số trong một số phiên bản
  return null;
}

function toVerifier(salt: unknown, hash: unknown, iter: unknown): Verifier | null {
  const s = bytes(salt);
  const h = bytes(hash);
  return s && h ? { salt: s, hash: h, iter: Number(iter) } : null;
}

function toUser(r: Row): User {
  return {
    recovery: toVerifier(r.rec_salt, r.rec_hash, r.rec_iter),
    vaultReset: toVerifier(r.vk_salt, r.vk_hash, r.vk_iter),
    resetOff: Number(r.vk_off ?? 0) === 1,
    pendingReset: r.reset_device ? { deviceId: r.reset_device as string, requestedAt: Number(r.reset_requested_at), readyAt: Number(r.reset_ready_at) } : null,
    id: r.id as string,
    username: r.username as string,
    salt: bytes(r.salt) ?? new Uint8Array(0),
    pwHash: bytes(r.pw_hash) ?? new Uint8Array(0),
    kdfIter: Number(r.kdf_iter ?? LEGACY_KDF_ITERATIONS),
    createdAt: r.created_at as number,
    termsVersion: (r.terms_version as string | null) ?? '',
    termsAt: Number(r.terms_at ?? 0),
  };
}

function toDevice(r: Row): Device {
  return {
    id: r.id as string,
    userId: r.user_id as string,
    name: r.name as string,
    refreshHash: r.refresh_hash as string,
    createdAt: r.created_at as number,
    lastSeen: r.last_seen as number,
    expiresAt: r.expires_at as number,
    revoked: (r.revoked as number) === 1,
    prevRefreshHash: (r.prev_refresh_hash as string | null) ?? null,
    rotatedAt: Number(r.rotated_at ?? 0),
  };
}

/** Bản D1 của [Store]. Lược đồ ở migrations/0001_init.sql. */
export class D1Store implements Store {
  db: D1Like;

  constructor(db: D1Like) {
    this.db = db;
  }

  async userByUsername(username: string): Promise<User | null> {
    const r = await this.db.prepare('SELECT * FROM users WHERE username = ?').bind(username).first<Row>();
    return r ? toUser(r) : null;
  }

  async countUsers(): Promise<number> {
    const r = await this.db.prepare('SELECT COUNT(*) AS n FROM users').first<Row>();
    return r ? Number(r.n) : 0;
  }

  async userById(id: string): Promise<User | null> {
    const r = await this.db.prepare('SELECT * FROM users WHERE id = ?').bind(id).first<Row>();
    return r ? toUser(r) : null;
  }

  async createUser(u: User): Promise<boolean> {
    const res = await this.db
      .prepare('INSERT OR IGNORE INTO users (id, username, salt, pw_hash, kdf_iter, created_at, terms_version, terms_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(u.id, u.username, u.salt, u.pwHash, u.kdfIter, u.createdAt, u.termsVersion ?? '', u.termsAt ?? 0)
      .run();
    return (res.meta?.changes ?? 0) > 0;
  }

  async setPassword(userId: string, salt: Uint8Array, pwHash: Uint8Array, kdfIter: number): Promise<void> {
    await this.db.prepare('UPDATE users SET salt = ?, pw_hash = ?, kdf_iter = ? WHERE id = ?').bind(salt, pwHash, kdfIter, userId).run();
  }

  async deleteUser(userId: string): Promise<void> {
    // Xóa từng bảng (không dựa vào ON DELETE CASCADE, vì khóa ngoại có thể không được bật).
    await this.db.batch([
      ...['unlock_events', 'vault_records', 'vault_meta', 'devices'].map((t) => this.db.prepare(`DELETE FROM ${t} WHERE user_id = ?`).bind(userId)),
      this.db.prepare('DELETE FROM users WHERE id = ?').bind(userId),
    ]);
  }

  async createDevice(d: Device): Promise<void> {
    await this.db
      .prepare('INSERT INTO devices (id, user_id, name, refresh_hash, created_at, last_seen, expires_at, revoked) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(d.id, d.userId, d.name, d.refreshHash, d.createdAt, d.lastSeen, d.expiresAt, d.revoked ? 1 : 0)
      .run();
  }

  async deviceById(id: string): Promise<Device | null> {
    const r = await this.db.prepare('SELECT * FROM devices WHERE id = ?').bind(id).first<Row>();
    return r ? toDevice(r) : null;
  }

  async deviceWithUser(deviceId: string): Promise<{ device: Device; user: User } | null> {
    const r = await this.db
      .prepare(
        'SELECT d.*, u.username, u.salt, u.pw_hash, u.kdf_iter, u.created_at AS user_created_at, u.terms_version, u.terms_at, ' +
          'u.rec_salt, u.rec_hash, u.rec_iter, u.vk_salt, u.vk_hash, u.vk_iter, u.vk_off, u.reset_device, u.reset_requested_at, u.reset_ready_at ' +
          'FROM devices d JOIN users u ON u.id = d.user_id WHERE d.id = ?',
      )
      .bind(deviceId)
      .first<Row>();
    return r ? { device: toDevice(r), user: toUser({ ...r, id: r.user_id, created_at: r.user_created_at }) } : null;
  }

  async purgeDeadDevices(userId: string, now: number): Promise<void> {
    await this.db.prepare('DELETE FROM devices WHERE user_id = ? AND (revoked = 1 OR expires_at <= ?)').bind(userId, now).run();
  }

  async deviceByRefreshHash(hash: string): Promise<Device | null> {
    const r = await this.db.prepare('SELECT * FROM devices WHERE refresh_hash = ?').bind(hash).first<Row>();
    return r ? toDevice(r) : null;
  }

  async deviceByPrevRefreshHash(hash: string): Promise<Device | null> {
    const r = await this.db.prepare('SELECT * FROM devices WHERE prev_refresh_hash = ?').bind(hash).first<Row>();
    return r ? toDevice(r) : null;
  }

  async updateDevice(id: string, patch: Partial<Pick<Device, 'refreshHash' | 'prevRefreshHash' | 'rotatedAt' | 'lastSeen' | 'expiresAt' | 'revoked'>>): Promise<void> {
    const sets: string[] = [];
    const vals: unknown[] = [];
    if (patch.refreshHash !== undefined) { sets.push('refresh_hash = ?'); vals.push(patch.refreshHash); }
    if (patch.prevRefreshHash !== undefined) { sets.push('prev_refresh_hash = ?'); vals.push(patch.prevRefreshHash); }
    if (patch.rotatedAt !== undefined) { sets.push('rotated_at = ?'); vals.push(patch.rotatedAt); }
    if (patch.lastSeen !== undefined) { sets.push('last_seen = ?'); vals.push(patch.lastSeen); }
    if (patch.expiresAt !== undefined) { sets.push('expires_at = ?'); vals.push(patch.expiresAt); }
    if (patch.revoked !== undefined) { sets.push('revoked = ?'); vals.push(patch.revoked ? 1 : 0); }
    if (sets.length === 0) return;
    await this.db.prepare(`UPDATE devices SET ${sets.join(', ')} WHERE id = ?`).bind(...vals, id).run();
  }

  async devicesOf(userId: string): Promise<Device[]> {
    const r = await this.db.prepare('SELECT * FROM devices WHERE user_id = ? AND revoked = 0 ORDER BY created_at').bind(userId).all<Row>();
    return (r.results ?? []).map(toDevice);
  }

  async revokeDevicesExcept(userId: string, keepId: string): Promise<void> {
    await this.db.prepare('UPDATE devices SET revoked = 1 WHERE user_id = ? AND id != ?').bind(userId, keepId).run();
  }

  async getVaultMeta(userId: string): Promise<VaultMeta | null> {
    const r = await this.db.prepare('SELECT * FROM vault_meta WHERE user_id = ?').bind(userId).first<Row>();
    if (!r) return null;
    return { userId, vaultId: r.vault_id as string, header: r.header as string, headerVersion: Number(r.header_version), keyEpoch: Number(r.key_epoch), seq: Number(r.seq) };
  }

  async createVaultMeta(userId: string, vaultId: string, header: string): Promise<boolean> {
    const res = await this.db
      .prepare('INSERT OR IGNORE INTO vault_meta (user_id, vault_id, header, header_version, key_epoch, seq) VALUES (?, ?, ?, 1, 1, 0)')
      .bind(userId, vaultId, header)
      .run();
    return (res.meta?.changes ?? 0) > 0;
  }

  async updateVaultHeader(userId: string, expectedVersion: number, header: string, dropRecovery = false): Promise<boolean> {
    const swap = this.db
      .prepare('UPDATE vault_meta SET header = ?, header_version = header_version + 1 WHERE user_id = ? AND header_version = ?')
      .bind(header, userId, expectedVersion);
    if (!dropRecovery) return ((await swap.run()).meta?.changes ?? 0) > 0;
    const done = await this.db.batch([
      this.db
        .prepare(`UPDATE users SET rec_salt = NULL, rec_hash = NULL, rec_iter = 0 WHERE id = ? AND ${AT_VERSION}`)
        .bind(userId, userId, expectedVersion),
      swap,
    ]);
    return (done[1]?.meta?.changes ?? 0) > 0;
  }

  async setRecovery(userId: string, v: Verifier | null): Promise<void> {
    await this.db
      .prepare('UPDATE users SET rec_salt = ?, rec_hash = ?, rec_iter = ? WHERE id = ?')
      .bind(v?.salt ?? null, v?.hash ?? null, v?.iter ?? 0, userId)
      .run();
  }

  // Trên D1, UPDATE không khớp dòng nào không làm hỏng `batch`. Vì vậy mọi câu trong một giao dịch đều mang cùng điều
  // kiện, và header được đổi SAU CÙNG: nó chỉ đổi khi câu cập nhật người dùng ngay trước đã ghi dấu mới (bản băm có
  // salt ngẫu nhiên nên không trùng giá trị nào khác).

  async updateHeaderAndRecovery(userId: string, expectedVersion: number, header: string, v: Verifier): Promise<boolean> {
    const done = await this.db.batch([
      this.db
        .prepare(`UPDATE users SET rec_salt = ?, rec_hash = ?, rec_iter = ? WHERE id = ? AND ${AT_VERSION}`)
        .bind(v.salt, v.hash, v.iter, userId, userId, expectedVersion),
      this.db
        .prepare('UPDATE vault_meta SET header = ?, header_version = header_version + 1 WHERE user_id = ? AND header_version = ? AND EXISTS (SELECT 1 FROM users WHERE id = ? AND rec_hash = ?)')
        .bind(header, userId, expectedVersion, userId, v.hash),
    ]);
    return (done[1]?.meta?.changes ?? 0) > 0;
  }

  async completeRecovery(userId: string, oldHash: Uint8Array, expectedVersion: number, header: string, password: PasswordUpdate, next: Verifier): Promise<boolean> {
    const done = await this.db.batch([
      this.db
        .prepare(`UPDATE devices SET revoked = 1 WHERE user_id = ? AND EXISTS (SELECT 1 FROM users WHERE id = ? AND rec_hash = ?) AND ${AT_VERSION}`)
        .bind(userId, userId, oldHash, userId, expectedVersion),
      this.db
        .prepare(
          'UPDATE users SET salt = ?, pw_hash = ?, kdf_iter = ?, rec_salt = ?, rec_hash = ?, rec_iter = ?, reset_device = NULL, reset_requested_at = 0, reset_ready_at = 0 ' +
            `WHERE id = ? AND rec_hash = ? AND ${AT_VERSION}`,
        )
        .bind(password.salt, password.pwHash, password.kdfIter, next.salt, next.hash, next.iter, userId, oldHash, userId, expectedVersion),
      this.swapAfterPassword(userId, expectedVersion, header, password.pwHash),
    ]);
    return (done[2]?.meta?.changes ?? 0) > 0;
  }

  private swapAfterPassword(userId: string, expectedVersion: number, header: string, pwHash: Uint8Array): D1Statement {
    return this.db
      .prepare('UPDATE vault_meta SET header = ?, header_version = header_version + 1 WHERE user_id = ? AND header_version = ? AND EXISTS (SELECT 1 FROM users WHERE id = ? AND pw_hash = ?)')
      .bind(header, userId, expectedVersion, userId, pwHash);
  }

  async setVaultReset(userId: string, v: Verifier | null, off: boolean): Promise<void> {
    const clear = v ? '' : ', reset_device = NULL, reset_requested_at = 0, reset_ready_at = 0';
    await this.db
      .prepare(`UPDATE users SET vk_salt = ?, vk_hash = ?, vk_iter = ?, vk_off = ?${clear} WHERE id = ?`)
      .bind(v?.salt ?? null, v?.hash ?? null, v?.iter ?? 0, off ? 1 : 0, userId)
      .run();
  }

  async startReset(userId: string, previousDevice: string | null, pending: PendingReset): Promise<boolean> {
    const res = await this.db
      .prepare('UPDATE users SET reset_device = ?, reset_requested_at = ?, reset_ready_at = ? WHERE id = ? AND reset_device IS ?')
      .bind(pending.deviceId, pending.requestedAt, pending.readyAt, userId, previousDevice)
      .run();
    return (res.meta?.changes ?? 0) > 0;
  }

  async clearReset(userId: string): Promise<void> {
    await this.db.prepare('UPDATE users SET reset_device = NULL, reset_requested_at = 0, reset_ready_at = 0 WHERE id = ?').bind(userId).run();
  }

  async completeReset(userId: string, pending: PendingReset, expectedVersion: number, header: string, password: PasswordUpdate, dropRecovery: boolean): Promise<boolean> {
    const same = 'EXISTS (SELECT 1 FROM users WHERE id = ? AND reset_device = ? AND reset_ready_at = ?)';
    const drop = dropRecovery ? ', rec_salt = NULL, rec_hash = NULL, rec_iter = 0' : '';
    const done = await this.db.batch([
      this.db
        .prepare(`UPDATE devices SET revoked = 1 WHERE user_id = ? AND id != ? AND ${same} AND ${AT_VERSION}`)
        .bind(userId, pending.deviceId, userId, pending.deviceId, pending.readyAt, userId, expectedVersion),
      this.db
        .prepare(
          `UPDATE users SET salt = ?, pw_hash = ?, kdf_iter = ?, reset_device = NULL, reset_requested_at = 0, reset_ready_at = 0${drop} ` +
            `WHERE id = ? AND reset_device = ? AND reset_ready_at = ? AND ${AT_VERSION}`,
        )
        .bind(password.salt, password.pwHash, password.kdfIter, userId, pending.deviceId, pending.readyAt, userId, expectedVersion),
      this.swapAfterPassword(userId, expectedVersion, header, password.pwHash),
    ]);
    return (done[2]?.meta?.changes ?? 0) > 0;
  }

  async usage(userId: string, ids: string[]): Promise<Usage> {
    const marks = ids.map(() => '?').join(',') || "''";
    const r = await this.db
      .prepare(
        'SELECT COUNT(*) AS n, COALESCE(SUM(length(blob)), 0) AS b, ' +
          `COALESCE(SUM(CASE WHEN record_id IN (${marks}) THEN 1 ELSE 0 END), 0) AS m, ` +
          `COALESCE(SUM(CASE WHEN record_id IN (${marks}) THEN length(blob) ELSE 0 END), 0) AS mb ` +
          'FROM vault_records WHERE user_id = ?',
      )
      .bind(...ids, ...ids, userId)
      .first<Row>();
    return { count: Number(r?.n ?? 0), bytes: Number(r?.b ?? 0), matched: Number(r?.m ?? 0), matchedBytes: Number(r?.mb ?? 0) };
  }

  async changesSince(userId: string, since: number, limit: number): Promise<VaultRecord[]> {
    const r = await this.db
      .prepare('SELECT record_id, rev, seq, blob FROM vault_records WHERE user_id = ? AND seq > ? ORDER BY seq LIMIT ?')
      .bind(userId, since, limit)
      .all<Row>();
    return (r.results ?? []).map((x) => ({ id: x.record_id as string, rev: Number(x.rev), seq: Number(x.seq), blob: bytes(x.blob) ?? new Uint8Array(0) }));
  }

  async writeRecords(userId: string, keyEpoch: number, changes: RecordChange[], now: number): Promise<WriteResult[]> {
    // Mỗi thay đổi hai câu: cấp seq mới, rồi ghi có điều kiện. Cả loạt là một giao dịch nên không ai đọc chen vào giữa.
    const statements: D1Statement[] = [];
    for (const c of changes) {
      statements.push(this.db.prepare('UPDATE vault_meta SET seq = seq + 1 WHERE user_id = ?').bind(userId));
      statements.push(
        c.expectedRev === 0
          ? this.db
              .prepare(
                'INSERT OR IGNORE INTO vault_records (user_id, record_id, rev, seq, blob, updated_at) ' +
                  'SELECT ?, ?, 1, seq, ?, ? FROM vault_meta WHERE user_id = ? AND key_epoch = ?',
              )
              .bind(userId, c.id, c.blob, now, userId, keyEpoch)
          : this.db
              .prepare(
                'UPDATE vault_records SET rev = rev + 1, seq = (SELECT seq FROM vault_meta WHERE user_id = ?), blob = ?, updated_at = ? ' +
                  'WHERE user_id = ? AND record_id = ? AND rev = ? AND EXISTS (SELECT 1 FROM vault_meta WHERE user_id = ? AND key_epoch = ?)',
              )
              .bind(userId, c.blob, now, userId, c.id, c.expectedRev, userId, keyEpoch),
      );
    }
    const done = await this.db.batch(statements);
    const results: WriteResult[] = changes.map((c, i) => {
      const ok = (done[2 * i + 1]?.meta?.changes ?? 0) > 0;
      return { id: c.id, ok, rev: ok ? c.expectedRev + 1 : 0 };
    });
    const lost = results.filter((r) => !r.ok);
    if (lost.length > 0) {
      const current = await this.db
        .prepare(`SELECT record_id, rev FROM vault_records WHERE user_id = ? AND record_id IN (${lost.map(() => '?').join(',')})`)
        .bind(userId, ...lost.map((r) => r.id))
        .all<Row>();
      for (const row of current.results ?? []) {
        const hit = lost.find((r) => r.id === row.record_id);
        if (hit) hit.rev = Number(row.rev);
      }
    }
    return results;
  }

  async addUnlockEvents(userId: string, events: { id: string; blob: Uint8Array }[], now: number, keep: number): Promise<void> {
    await this.db.batch([
      ...events.map((e) =>
        this.db.prepare('INSERT OR IGNORE INTO unlock_events (user_id, event_id, created_at, blob) VALUES (?, ?, ?, ?)').bind(userId, e.id, now, e.blob),
      ),
      // Dòng thứ `keep + 1` tính từ mới nhất và mọi dòng cũ hơn nó bị xóa. Chưa đủ số thì câu con rỗng, không xóa gì.
      this.db
        .prepare('DELETE FROM unlock_events WHERE user_id = ? AND seq <= (SELECT seq FROM unlock_events WHERE user_id = ? ORDER BY seq DESC LIMIT 1 OFFSET ?)')
        .bind(userId, userId, keep),
    ]);
  }

  async unlockEvents(userId: string, limit: number): Promise<UnlockEvent[]> {
    const r = await this.db
      .prepare('SELECT event_id, created_at, blob FROM unlock_events WHERE user_id = ? ORDER BY seq DESC LIMIT ?')
      .bind(userId, limit)
      .all<Row>();
    return (r.results ?? []).map((x) => ({ id: x.event_id as string, createdAt: Number(x.created_at), blob: bytes(x.blob) ?? new Uint8Array(0) }));
  }

  async getAttempts(keys: string[]): Promise<Map<string, Attempt>> {
    const r = await this.db
      .prepare(`SELECT key, count, locked_until FROM attempts WHERE key IN (${keys.map(() => '?').join(',')})`)
      .bind(...keys)
      .all<Row>();
    return new Map((r.results ?? []).map((x) => [x.key as string, { count: x.count as number, lockedUntil: x.locked_until as number }]));
  }

  async bumpFailure(key: string, now: number): Promise<number> {
    // Một câu duy nhất: nhiều yêu cầu song song vẫn đếm đúng, mỗi yêu cầu nhận một số lần khác nhau.
    const r = await this.db
      .prepare(
        'INSERT INTO attempts (key, count, locked_until, updated_at) VALUES (?, 1, 0, ?) ' +
          'ON CONFLICT(key) DO UPDATE SET count = count + 1, updated_at = excluded.updated_at RETURNING count',
      )
      .bind(key, now)
      .first<Row>();
    return r ? (r.count as number) : 1;
  }

  async lockUntil(key: string, until: number): Promise<void> {
    await this.db.prepare('UPDATE attempts SET locked_until = ? WHERE key = ?').bind(until, key).run();
  }

  async clearAttempts(keys: string[]): Promise<void> {
    if (keys.length === 0) return;
    await this.db.prepare(`DELETE FROM attempts WHERE key IN (${keys.map(() => '?').join(',')})`).bind(...keys).run();
  }

  async purgeAttempts(before: number): Promise<void> {
    await this.db.prepare('DELETE FROM attempts WHERE updated_at < ?').bind(before).run();
  }
}
