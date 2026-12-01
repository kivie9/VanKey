import type { Attempt, Device, PasswordUpdate, PendingReset, RecordChange, Store, UnlockEvent, Usage, User, VaultMeta, VaultRecord, Verifier, WriteResult } from './store.ts';
import { timingSafeEqual } from './util.ts';

/** Lưu trong bộ nhớ: cho test và chạy thử cục bộ. Mọi thay đổi chạy đồng bộ nên tự nhiên là nguyên tử. */
export class MemoryStore implements Store {
  users = new Map<string, User>();
  devices = new Map<string, Device>();
  vaults = new Map<string, VaultMeta>();
  /** userId -> (recordId -> dòng). */
  records = new Map<string, Map<string, VaultRecord>>();
  attempts = new Map<string, Attempt & { updatedAt: number }>();
  /** userId -> sự kiện, cũ nhất trước (thứ tự nhận). */
  unlocks = new Map<string, UnlockEvent[]>();

  async userByUsername(username: string): Promise<User | null> {
    for (const u of this.users.values()) if (u.username === username) return { ...u };
    return null;
  }

  async countUsers(): Promise<number> {
    return this.users.size;
  }

  async userById(id: string): Promise<User | null> {
    const u = this.users.get(id);
    return u ? { ...u } : null;
  }

  async createUser(u: User): Promise<boolean> {
    if (await this.userByUsername(u.username)) return false;
    this.users.set(u.id, u);
    return true;
  }

  async setPassword(userId: string, salt: Uint8Array, pwHash: Uint8Array, kdfIter: number): Promise<void> {
    const u = this.users.get(userId);
    if (u) Object.assign(u, { salt, pwHash, kdfIter });
  }

  async deleteUser(userId: string): Promise<void> {
    this.vaults.delete(userId);
    this.records.delete(userId);
    this.unlocks.delete(userId);
    for (const [id, d] of this.devices) if (d.userId === userId) this.devices.delete(id);
    this.users.delete(userId);
  }

  async createDevice(d: Device): Promise<void> {
    this.devices.set(d.id, { ...d });
  }

  async deviceById(id: string): Promise<Device | null> {
    const d = this.devices.get(id);
    return d ? { ...d } : null;
  }

  async deviceWithUser(deviceId: string): Promise<{ device: Device; user: User } | null> {
    const device = await this.deviceById(deviceId);
    const user = device && (await this.userById(device.userId));
    return device && user ? { device, user } : null;
  }

  async purgeDeadDevices(userId: string, now: number): Promise<void> {
    for (const [id, d] of this.devices) if (d.userId === userId && (d.revoked || d.expiresAt <= now)) this.devices.delete(id);
  }

  async deviceByRefreshHash(hash: string): Promise<Device | null> {
    for (const d of this.devices.values()) if (d.refreshHash === hash) return { ...d };
    return null;
  }

  async deviceByPrevRefreshHash(hash: string): Promise<Device | null> {
    for (const d of this.devices.values()) if (d.prevRefreshHash === hash) return { ...d };
    return null;
  }

  async updateDevice(id: string, patch: Partial<Pick<Device, 'refreshHash' | 'prevRefreshHash' | 'rotatedAt' | 'lastSeen' | 'expiresAt' | 'revoked'>>): Promise<void> {
    const d = this.devices.get(id);
    if (d) Object.assign(d, patch);
  }

  async devicesOf(userId: string): Promise<Device[]> {
    return [...this.devices.values()].filter((d) => d.userId === userId && !d.revoked).map((d) => ({ ...d }));
  }

  async revokeDevicesExcept(userId: string, keepId: string): Promise<void> {
    for (const d of this.devices.values()) if (d.userId === userId && d.id !== keepId) d.revoked = true;
  }

  async getVaultMeta(userId: string): Promise<VaultMeta | null> {
    const v = this.vaults.get(userId);
    return v ? { ...v } : null;
  }

  async createVaultMeta(userId: string, vaultId: string, header: string): Promise<boolean> {
    if (this.vaults.has(userId)) return false;
    this.vaults.set(userId, { userId, vaultId, header, headerVersion: 1, keyEpoch: 1, seq: 0 });
    return true;
  }

  async updateVaultHeader(userId: string, expectedVersion: number, header: string, dropRecovery = false): Promise<boolean> {
    if (!this.swapHeader(userId, expectedVersion, header)) return false;
    const u = this.users.get(userId);
    if (u && dropRecovery) u.recovery = null;
    return true;
  }

  private swapHeader(userId: string, expectedVersion: number, header: string): boolean {
    const v = this.vaults.get(userId);
    if (!v || v.headerVersion !== expectedVersion) return false;
    v.header = header;
    v.headerVersion += 1;
    return true;
  }

  async setRecovery(userId: string, v: Verifier | null): Promise<void> {
    const u = this.users.get(userId);
    if (u) u.recovery = v;
  }

  async updateHeaderAndRecovery(userId: string, expectedVersion: number, header: string, v: Verifier): Promise<boolean> {
    const u = this.users.get(userId);
    if (!u || !this.swapHeader(userId, expectedVersion, header)) return false;
    u.recovery = v;
    return true;
  }

  async completeRecovery(userId: string, oldHash: Uint8Array, expectedVersion: number, header: string, password: PasswordUpdate, next: Verifier): Promise<boolean> {
    const u = this.users.get(userId);
    if (!u?.recovery || !timingSafeEqual(u.recovery.hash, oldHash) || !this.swapHeader(userId, expectedVersion, header)) return false;
    Object.assign(u, password, { recovery: next, pendingReset: null });
    for (const d of this.devices.values()) if (d.userId === userId) d.revoked = true;
    return true;
  }

  async setVaultReset(userId: string, v: Verifier | null, off: boolean): Promise<void> {
    const u = this.users.get(userId);
    if (!u) return;
    u.vaultReset = v;
    u.resetOff = off;
    if (!v) u.pendingReset = null;
  }

  async startReset(userId: string, previousDevice: string | null, pending: PendingReset): Promise<boolean> {
    const u = this.users.get(userId);
    if (!u || (u.pendingReset?.deviceId ?? null) !== previousDevice) return false;
    u.pendingReset = { ...pending };
    return true;
  }

  async clearReset(userId: string): Promise<void> {
    const u = this.users.get(userId);
    if (u) u.pendingReset = null;
  }

  async completeReset(userId: string, pending: PendingReset, expectedVersion: number, header: string, password: PasswordUpdate, dropRecovery: boolean): Promise<boolean> {
    const u = this.users.get(userId);
    const p = u?.pendingReset;
    if (!u || p?.deviceId !== pending.deviceId || p.readyAt !== pending.readyAt || !this.swapHeader(userId, expectedVersion, header)) return false;
    Object.assign(u, password, { pendingReset: null });
    if (dropRecovery) u.recovery = null;
    await this.revokeDevicesExcept(userId, pending.deviceId);
    return true;
  }

  async usage(userId: string, ids: string[]): Promise<Usage> {
    const out: Usage = { count: 0, bytes: 0, matched: 0, matchedBytes: 0 };
    for (const r of this.records.get(userId)?.values() ?? []) {
      out.count += 1;
      out.bytes += r.blob.length;
      if (ids.includes(r.id)) {
        out.matched += 1;
        out.matchedBytes += r.blob.length;
      }
    }
    return out;
  }

  async changesSince(userId: string, since: number, limit: number): Promise<VaultRecord[]> {
    return [...(this.records.get(userId)?.values() ?? [])]
      .filter((r) => r.seq > since)
      .sort((a, b) => a.seq - b.seq)
      .slice(0, limit)
      .map((r) => ({ ...r, blob: new Uint8Array(r.blob) }));
  }

  async writeRecords(userId: string, keyEpoch: number, changes: RecordChange[], _now: number): Promise<WriteResult[]> {
    const meta = this.vaults.get(userId);
    const rows = this.records.get(userId) ?? new Map<string, VaultRecord>();
    this.records.set(userId, rows);
    return changes.map((c) => {
      const cur = rows.get(c.id);
      if (!meta || meta.keyEpoch !== keyEpoch || (cur?.rev ?? 0) !== c.expectedRev) return { id: c.id, ok: false, rev: cur?.rev ?? 0 };
      meta.seq += 1;
      const rev = c.expectedRev + 1;
      rows.set(c.id, { id: c.id, rev, seq: meta.seq, blob: new Uint8Array(c.blob) });
      return { id: c.id, ok: true, rev };
    });
  }

  async addUnlockEvents(userId: string, events: { id: string; blob: Uint8Array }[], now: number, keep: number): Promise<void> {
    const list = this.unlocks.get(userId) ?? [];
    for (const e of events) if (!list.some((x) => x.id === e.id)) list.push({ id: e.id, createdAt: now, blob: new Uint8Array(e.blob) });
    this.unlocks.set(userId, list.slice(-keep));
  }

  async unlockEvents(userId: string, limit: number): Promise<UnlockEvent[]> {
    return (this.unlocks.get(userId) ?? []).slice(-limit).reverse();
  }

  async getAttempts(keys: string[]): Promise<Map<string, Attempt>> {
    const out = new Map<string, Attempt>();
    for (const k of keys) {
      const a = this.attempts.get(k);
      if (a) out.set(k, { count: a.count, lockedUntil: a.lockedUntil });
    }
    return out;
  }

  async bumpFailure(key: string, now: number): Promise<number> {
    const a = this.attempts.get(key) ?? { count: 0, lockedUntil: 0, updatedAt: now };
    a.count += 1;
    a.updatedAt = now;
    this.attempts.set(key, a);
    return a.count;
  }

  async lockUntil(key: string, until: number): Promise<void> {
    const a = this.attempts.get(key);
    if (a) a.lockedUntil = until;
  }

  async clearAttempts(keys: string[]): Promise<void> {
    for (const k of keys) this.attempts.delete(k);
  }

  async purgeAttempts(before: number): Promise<void> {
    for (const [k, a] of this.attempts) if (a.updatedAt < before) this.attempts.delete(k);
  }
}
