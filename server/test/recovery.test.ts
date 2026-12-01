// Khôi phục khi quên mật khẩu: bằng recovery key, và đặt lại từ thiết bị còn mở được kho. Chạy trên cả hai bản lưu trữ.
import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import { D1Store } from '../src/d1_store.ts';
import { createHandler, REFRESH_TTL, RESET_DELAY, RESET_WINDOW, TERMS_VERSION } from '../src/handler.ts';
import { MemoryStore } from '../src/memory_store.ts';
import type { Store } from '../src/store.ts';
import { toBase64 } from '../src/util.ts';
import { sqliteD1 } from './sqlite_d1.ts';

const USER = 'quen.mat.khau';
const key = (seed: number) => toBase64(new Uint8Array(32).fill(seed));
const PASS = key(1);
const NEW_PASS = key(2);
const REC = key(3);
const NEW_REC = key(4);
const VK = key(5);

const header = (n: number, rec = 'r1') => ({
  vaultId: 'vault-1',
  slotsRev: n,
  keyslots: [
    { id: 'p', type: 'passphrase', wrap: { ct: `p${n}` } },
    { id: 'r', type: 'recovery', wrap: { ct: rec } },
  ],
});

type Res = { status: number; body: any };

function setup(store: Store) {
  let t = 1_800_000_000;
  const handler = createHandler({ store, config: { tokenSecret: 'x'.repeat(40) }, now: () => t });
  let ip = '198.51.100.1';
  async function call(method: string, path: string, body?: unknown, token?: string, headers: Record<string, string> = {}): Promise<Res> {
    const h: Record<string, string> = { 'cf-connecting-ip': ip, ...headers };
    if (token) h.authorization = `Bearer ${token}`;
    const r = await handler(new Request(`http://x${path}`, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) }));
    const text = await r.text();
    return { status: r.status, body: text ? JSON.parse(text) : null };
  }
  const register = async (extra: object = {}) => {
    const r = await call('POST', '/auth/register', { termsVersion: TERMS_VERSION, username: USER, authKey: PASS, deviceName: 'A', ...extra });
    assert.equal(r.status, 200, JSON.stringify(r.body));
    assert.equal((await call('POST', '/v2/vault', { header: header(0) }, r.body.accessToken)).status, 200);
    return r.body as { accessToken: string; refreshToken: string; deviceId: string };
  };
  const login = (authKey: string, deviceName = 'B') => call('POST', '/auth/login', { username: USER, authKey, deviceName });
  /** Token truy cập sống 15 phút: sau khi chỉnh đồng hồ phải làm mới. */
  const fresh = async (s: { refreshToken: string; accessToken: string }) => {
    const r = await call('POST', '/auth/refresh', { refreshToken: s.refreshToken });
    assert.equal(r.status, 200, JSON.stringify(r.body));
    Object.assign(s, r.body);
    return s.accessToken;
  };
  return { call, register, login, fresh, now: () => t, advance: (s: number) => (t += s), fromIp: (v: string) => (ip = v) };
}

const stores: [string, () => Store][] = [
  ['bộ nhớ', () => new MemoryStore()],
  ['D1 (SQLite)', () => new D1Store(sqliteD1())],
];

for (const [name, make] of stores) {
  describe(`khôi phục bằng recovery key, ${name}`, () => {
    test('bật và tắt đòi đúng mật khẩu; chỉ có token thì không được', async () => {
      const s = setup(make());
      const a = await s.register();
      assert.deepEqual((await s.call('GET', '/auth/recovery', undefined, a.accessToken)).body, { enabled: false });
      assert.equal((await s.call('PUT', '/auth/recovery', { recoveryAuthKey: REC }, a.accessToken)).status, 403);
      assert.equal((await s.call('PUT', '/auth/recovery', { authKey: key(9), recoveryAuthKey: REC }, a.accessToken)).status, 403);
      assert.equal((await s.call('PUT', '/auth/recovery', { authKey: PASS, recoveryAuthKey: REC }, a.accessToken)).status, 204);
      assert.deepEqual((await s.call('GET', '/auth/recovery', undefined, a.accessToken)).body, { enabled: true });
      assert.equal((await s.call('DELETE', '/auth/recovery', {}, a.accessToken)).status, 403);
      assert.equal((await s.call('DELETE', '/auth/recovery', { authKey: PASS }, a.accessToken)).status, 204);
      assert.deepEqual((await s.call('GET', '/auth/recovery', undefined, a.accessToken)).body, { enabled: false });
    });

    test('begin: mã đúng trả header; mã sai, chưa bật và không có tài khoản trả cùng phản hồi', async () => {
      const s = setup(make());
      await s.register({ recoveryAuthKey: REC });
      const ok = await s.call('POST', '/auth/recover/begin', { username: USER.toUpperCase(), recoveryAuthKey: REC });
      assert.equal(ok.status, 200);
      assert.deepEqual(ok.body, { vaultId: 'vault-1', header: header(0), headerVersion: 1 });
      const wrong = await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: key(9) });
      const nobody = await s.call('POST', '/auth/recover/begin', { username: 'khong.co', recoveryAuthKey: REC });
      assert.equal(wrong.status, 401);
      assert.deepEqual(nobody, wrong);
      const off = setup(make());
      await off.register();
      assert.deepEqual(await off.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: REC }), wrong);
    });

    test('dò mã bị khóa, nhưng không khóa việc đăng nhập bằng mật khẩu từ cùng địa chỉ', async () => {
      const s = setup(make());
      await s.register({ recoveryAuthKey: REC });
      for (let i = 0; i < 5; i++) assert.equal((await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: key(9) })).status, 401);
      const locked = await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: REC });
      assert.equal(locked.status, 429);
      assert.ok(locked.body.retryAfter > 0);
      assert.equal((await s.login(PASS)).status, 200);
    });

    test('complete: mật khẩu và mã cũ hết hiệu lực, phiên cũ bị gỡ, phiên mới dùng được', async () => {
      const s = setup(make());
      const a = await s.register({ recoveryAuthKey: REC });
      const body = { username: USER, recoveryAuthKey: REC, newAuthKey: NEW_PASS, newRecoveryAuthKey: NEW_REC, header: header(1, 'r2'), headerVersion: 1, deviceName: 'Mới' };
      const done = await s.call('POST', '/auth/recover/complete', body);
      assert.equal(done.status, 200, JSON.stringify(done.body));
      assert.equal((await s.call('GET', '/v2/vault', undefined, a.accessToken)).status, 401);
      assert.equal((await s.call('POST', '/auth/refresh', { refreshToken: a.refreshToken })).status, 401);
      const vault = await s.call('GET', '/v2/vault', undefined, done.body.accessToken);
      assert.deepEqual(vault.body.header, header(1, 'r2'));
      assert.equal(vault.body.headerVersion, 2);
      assert.equal((await s.login(PASS)).status, 401);
      assert.equal((await s.login(NEW_PASS)).status, 200);
      assert.equal((await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: REC })).status, 401);
      assert.equal((await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: NEW_REC })).status, 200);
    });

    test('complete với phiên bản header cũ, hoặc hai yêu cầu song song: không có trạng thái một phần', async () => {
      const s = setup(make());
      const a = await s.register({ recoveryAuthKey: REC });
      const body = (version: number) => ({ username: USER, recoveryAuthKey: REC, newAuthKey: NEW_PASS, newRecoveryAuthKey: NEW_REC, header: header(1, 'r2'), headerVersion: version });
      for (const v of [0, 2, 99]) assert.equal((await s.call('POST', '/auth/recover/complete', body(v))).status, 409);
      assert.equal((await s.call('GET', '/v2/vault', undefined, a.accessToken)).status, 200);
      assert.equal((await s.login(PASS)).status, 200);
      assert.equal((await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: REC })).status, 200);
      const both = await Promise.all([s.call('POST', '/auth/recover/complete', body(1)), s.call('POST', '/auth/recover/complete', body(1))]);
      assert.equal(both.filter((r) => r.status === 200).length, 1);
    });

    test('đổi khe recovery qua PUT header làm mã kiểm tra hết hiệu lực; đổi khe khác thì giữ', async () => {
      const s = setup(make());
      const a = await s.register({ recoveryAuthKey: REC });
      assert.equal((await s.call('PUT', '/v2/vault/header', { header: header(1) }, a.accessToken, { 'if-match': '"h1"' })).status, 200);
      assert.equal((await s.call('GET', '/auth/recovery', undefined, a.accessToken)).body.enabled, true);
      // Phiên bản lệch: không đổi gì, kể cả mã kiểm tra.
      assert.equal((await s.call('PUT', '/v2/vault/header', { header: header(2, 'r2') }, a.accessToken, { 'if-match': '"h1"' })).status, 409);
      assert.equal((await s.call('GET', '/auth/recovery', undefined, a.accessToken)).body.enabled, true);
      assert.equal((await s.call('PUT', '/v2/vault/header', { header: header(2, 'r2') }, a.accessToken, { 'if-match': '"h2"' })).status, 200);
      assert.equal((await s.call('GET', '/auth/recovery', undefined, a.accessToken)).body.enabled, false);
    });

    test('PUT /auth/recovery kèm header: đổi cả hai hoặc không đổi gì', async () => {
      const s = setup(make());
      const a = await s.register({ recoveryAuthKey: REC });
      const put = (version: number) => s.call('PUT', '/auth/recovery', { authKey: PASS, recoveryAuthKey: NEW_REC, header: header(1, 'r2'), headerVersion: version }, a.accessToken);
      assert.equal((await put(7)).status, 409);
      assert.equal((await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: REC })).status, 200);
      assert.equal((await put(1)).status, 204);
      const b = await s.call('POST', '/auth/recover/begin', { username: USER, recoveryAuthKey: NEW_REC });
      assert.deepEqual(b.body.header, header(1, 'r2'));
    });
  });

  describe(`đặt lại từ thiết bị còn kho, ${name}`, () => {
    async function ready() {
      const s = setup(make());
      const a = await s.register();
      assert.equal((await s.call('PUT', '/auth/vault-reset', { authKey: PASS, resetAuthKey: VK }, a.accessToken)).status, 204);
      const request = (token = a.accessToken) => s.call('POST', '/auth/vault-reset/request', { resetAuthKey: VK }, token);
      const complete = (token = a.accessToken, extra: object = {}) =>
        s.call('POST', '/auth/vault-reset/complete', { resetAuthKey: VK, newAuthKey: NEW_PASS, header: header(1), headerVersion: 1, ...extra }, token);
      const status = async (token = a.accessToken) => (await s.call('GET', '/auth/vault-reset', undefined, token)).body;
      return { ...s, a, request, complete, status };
    }

    test('đăng ký mã đòi mật khẩu; chưa đăng ký thì không gửi yêu cầu được', async () => {
      const s = setup(make());
      const a = await s.register();
      assert.equal((await s.call('PUT', '/auth/vault-reset', { resetAuthKey: VK }, a.accessToken)).status, 403);
      const none = await s.call('POST', '/auth/vault-reset/request', { resetAuthKey: VK }, a.accessToken);
      assert.equal(none.status, 409);
      assert.equal(none.body.error, 'reset_unavailable');
    });

    test('sai mã bị từ chối và bị đếm', async () => {
      const s = await ready();
      for (let i = 0; i < 5; i++) {
        const r = await s.call('POST', '/auth/vault-reset/request', { resetAuthKey: key(9) }, s.a.accessToken);
        assert.equal(r.status, 403);
        assert.equal(r.body.error, 'invalid_reset_proof');
      }
      assert.equal((await s.request()).status, 429);
    });

    test('đủ thời gian chờ mới hoàn tất được; sau đó mật khẩu mới dùng được và thiết bị khác bị gỡ', async () => {
      const s = await ready();
      const other = (await s.login(PASS)).body;
      const r = await s.request();
      assert.equal(r.status, 200, JSON.stringify(r.body));
      assert.equal(r.body.readyAt, s.now() + RESET_DELAY);
      assert.equal((await s.complete()).body.error, 'reset_not_ready');
      s.advance(RESET_DELAY - 1);
      assert.equal((await s.complete(await s.fresh(s.a))).body.error, 'reset_not_ready');
      s.advance(1);
      // Gửi lại không dời thời điểm.
      assert.equal((await s.request(s.a.accessToken)).body.readyAt, r.body.readyAt);
      assert.equal((await s.complete(s.a.accessToken, { headerVersion: 9 })).status, 409);
      assert.equal((await s.login(PASS)).status, 200); // đăng nhập đúng mật khẩu cũ hủy yêu cầu
      assert.equal((await s.complete(s.a.accessToken)).body.error, 'no_reset');
      assert.equal((await s.request(s.a.accessToken)).status, 200);
      s.advance(RESET_DELAY);
      const done = await s.complete(await s.fresh(s.a));
      assert.equal(done.status, 204, JSON.stringify(done.body));
      assert.equal((await s.login(PASS)).status, 401);
      assert.equal((await s.login(NEW_PASS)).status, 200);
      assert.equal((await s.call('POST', '/auth/refresh', { refreshToken: other.refreshToken })).status, 401);
      assert.equal((await s.call('GET', '/v2/vault', undefined, s.a.accessToken)).body.headerVersion, 2);
      assert.equal((await s.status()).pending, null);
    });

    test('thiết bị khác thấy yêu cầu, không gửi đè, không hủy bằng mã kho, hủy được bằng mật khẩu', async () => {
      const s = await ready();
      const other = (await s.login(PASS, 'Máy khác')).body;
      await s.request();
      const seen = await s.status(other.accessToken);
      assert.equal(seen.pending.own, false);
      assert.equal(seen.pending.deviceName, 'A');
      const changes = await s.call('GET', '/v2/changes?since=0', undefined, other.accessToken);
      assert.equal(changes.body.resetPending.deviceName, 'A');
      assert.equal((await s.request(other.accessToken)).body.error, 'reset_pending');
      assert.equal((await s.call('POST', '/auth/vault-reset/cancel', { resetAuthKey: VK }, other.accessToken)).status, 403);
      assert.equal((await s.complete(other.accessToken)).body.error, 'no_reset');
      assert.equal((await s.call('POST', '/auth/vault-reset/cancel', { authKey: key(9) }, other.accessToken)).status, 403);
      assert.equal((await s.call('POST', '/auth/vault-reset/cancel', { authKey: PASS }, other.accessToken)).status, 204);
      assert.equal((await s.status()).pending, null);
    });

    test('thiết bị gửi tự hủy được; bị gỡ hoặc đăng xuất thì yêu cầu mất hiệu lực', async () => {
      const s = await ready();
      await s.request();
      assert.equal((await s.call('POST', '/auth/vault-reset/cancel', { resetAuthKey: VK }, s.a.accessToken)).status, 204);
      assert.equal((await s.status()).pending, null);
      const other = (await s.login(PASS)).body;
      await s.request();
      assert.equal((await s.call('DELETE', `/devices/${s.a.deviceId}`, undefined, other.accessToken)).status, 204);
      assert.equal((await s.status(other.accessToken)).pending, null);
      assert.equal((await s.request(other.accessToken)).status, 200); // thay được yêu cầu đã chết
    });

    test('quá hạn hoàn tất thì phải gửi lại; phiên sắp hết hạn thì không nhận yêu cầu', async () => {
      const s = await ready();
      await s.request();
      s.advance(RESET_DELAY + RESET_WINDOW);
      await s.fresh(s.a);
      assert.equal((await s.status(s.a.accessToken)).pending, null);
      assert.equal((await s.complete(s.a.accessToken)).body.error, 'no_reset');
      s.advance(REFRESH_TTL - RESET_DELAY - RESET_WINDOW - 3600);
      const late = await s.request(await s.fresh(s.a));
      assert.equal(late.status, 409);
      assert.equal(late.body.error, 'session_too_short');
    });

    test('người dùng tắt thì mã và yêu cầu bị xóa', async () => {
      const s = await ready();
      await s.request();
      assert.equal((await s.call('DELETE', '/auth/vault-reset', { authKey: PASS }, s.a.accessToken)).status, 204);
      const st = await s.status();
      assert.deepEqual([st.registered, st.off, st.pending], [false, true, null]);
      assert.equal((await s.request()).body.error, 'reset_unavailable');
    });

    test('đặt lại giữ khôi phục bằng recovery key; header đổi khe recovery thì tắt nó', async () => {
      for (const [slot, enabled] of [['r1', true], ['r2', false]] as const) {
        const s = await ready();
        assert.equal((await s.call('PUT', '/auth/recovery', { authKey: PASS, recoveryAuthKey: REC }, s.a.accessToken)).status, 204);
        await s.request();
        s.advance(RESET_DELAY);
        assert.equal((await s.complete(await s.fresh(s.a), { header: header(1, slot) })).status, 204);
        assert.equal((await s.call('GET', '/auth/recovery', undefined, s.a.accessToken)).body.enabled, enabled);
      }
    });
  });
}
