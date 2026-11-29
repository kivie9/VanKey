import type { Attempt, Device, RecordChange, Store, Usage, User, VaultMeta, VaultRecord, WriteResult } from './store.ts';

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

function bytes(v: unknown): Uint8Array | null {
  if (v == null) return null;
  if (v instanceof Uint8Array) return v;
  if (v instanceof ArrayBuffer) return new Uint8Array(v);
  if (Array.isArray(v)) return new Uint8Array(v as number[]); // D1 trả BLOB dạng mảng số trong một số phiên bản
  return null;
}

function toUser(r: Row): User {
  return {
    id: r.id as string,
    username: r.username as string,
    salt: bytes(r.salt) ?? new Uint8Array(0),
    pwHash: bytes(r.pw_hash) ?? new Uint8Array(0),
    kdfIter: Number(r.kdf_iter ?? 100000),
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
    await this.db.prepare('DELETE FROM vault_records WHERE user_id = ?').bind(userId).run();
    await this.db.prepare('DELETE FROM vault_meta WHERE user_id = ?').bind(userId).run();
    await this.db.prepare('DELETE FROM devices WHERE user_id = ?').bind(userId).run();
    await this.db.prepare('DELETE FROM users WHERE id = ?').bind(userId).run();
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

  async updateVaultHeader(userId: string, expectedVersion: number, header: string): Promise<boolean> {
    const res = await this.db
      .prepare('UPDATE vault_meta SET header = ?, header_version = header_version + 1 WHERE user_id = ? AND header_version = ?')
      .bind(header, userId, expectedVersion)
      .run();
    return (res.meta?.changes ?? 0) > 0;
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

  async getAttempt(key: string): Promise<Attempt> {
    const r = await this.db.prepare('SELECT count, locked_until FROM attempts WHERE key = ?').bind(key).first<Row>();
    return r ? { count: r.count as number, lockedUntil: r.locked_until as number } : { count: 0, lockedUntil: 0 };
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

  async clearAttempt(key: string): Promise<void> {
    await this.db.prepare('DELETE FROM attempts WHERE key = ?').bind(key).run();
  }

  async purgeAttempts(before: number): Promise<void> {
    await this.db.prepare('DELETE FROM attempts WHERE updated_at < ?').bind(before).run();
  }
}
