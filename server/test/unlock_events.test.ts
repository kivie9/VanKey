// Lịch sử mở khóa ở bảng riêng. Mỗi test chạy trên cả MemoryStore lẫn D1Store (SQLite thật).
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createBackup } from '../src/backup.ts';
import { D1Store } from '../src/d1_store.ts';
import { createHandler, MAX_UNLOCK_BYTES, MAX_UNLOCK_EVENTS, MAX_UNLOCK_PUSH, REFRESH_TTL, TERMS_VERSION } from '../src/handler.ts';
import { MemoryStore } from '../src/memory_store.ts';
import type { Store } from '../src/store.ts';
import { fromBase64, toBase64 } from '../src/util.ts';
import { sqliteD1 } from './sqlite_d1.ts';

const AUTH = toBase64(new Uint8Array(32).fill(1));
const blob = (fill = 7, n = 200) => toBase64(new Uint8Array(n).fill(fill));

async function setup(store: Store) {
  const clock = { t: 1_800_000_000 };
  const handler = createHandler({ store, config: { tokenSecret: 'x'.repeat(40) }, now: () => clock.t });
  const call = async (method: string, path: string, o: { body?: unknown; token?: string } = {}) => {
    const headers: Record<string, string> = { 'cf-connecting-ip': '198.51.100.7' };
    if (o.token) headers.authorization = `Bearer ${o.token}`;
    const res = await handler(new Request(`http://x${path}`, { method, headers, body: o.body === undefined ? undefined : JSON.stringify(o.body) }));
    const text = await res.text();
    return { status: res.status, body: (text ? JSON.parse(text) : null) as any };
  };
  const enter = async (path: '/auth/register' | '/auth/login', username: string) => {
    const r = await call('POST', path, { body: { termsVersion: TERMS_VERSION, username, authKey: AUTH, deviceName: 'A' } });
    assert.equal(r.status, 200);
    return r.body as { accessToken: string; accountId: string; deviceId: string };
  };
  const a = await enter('/auth/register', 'minh.van');
  const push = (events: unknown, token = a.accessToken) => call('POST', '/v2/unlock-events', { token, body: { events } });
  const list = async (token = a.accessToken) => (await call('GET', '/v2/unlock-events', { token })).body.events as { id: string; createdAt: number; blob: string }[];
  return { store, clock, call, enter, a, push, list };
}

for (const [name, make] of [['bộ nhớ', () => new MemoryStore()], ['D1', () => new D1Store(sqliteD1())]] as [string, () => Store][]) {
  const t = (title: string, body: (s: Awaited<ReturnType<typeof setup>>) => Promise<void>) => test(`lịch sử (${name}): ${title}`, async () => body(await setup(make())));

  t('ghi rồi đọc đúng byte, mới nhất trước; gửi lại cùng id không tạo trùng, không sửa', async (s) => {
    assert.deepEqual(await s.list(), []);
    assert.equal((await s.push([{ id: 'e1', blob: blob(1) }, { id: 'e2', blob: blob(2) }])).status, 204);
    s.clock.t += 10;
    assert.equal((await s.push([{ id: 'e1', blob: blob(9) }, { id: 'e3', blob: blob(3) }])).status, 204);
    const events = await s.list();
    assert.deepEqual(events.map((e) => [e.id, fromBase64(e.blob)[0]]), [['e3', 3], ['e2', 2], ['e1', 1]]);
    assert.equal(events[0].createdAt - events[2].createdAt, 10);
  });

  t('chỉ giữ số dòng giới hạn, bỏ dòng cũ nhất', async (s) => {
    const total = MAX_UNLOCK_EVENTS + 25;
    for (let i = 0; i < total; i += MAX_UNLOCK_PUSH) {
      const batch = Array.from({ length: Math.min(MAX_UNLOCK_PUSH, total - i) }, (_, k) => ({ id: `e${i + k}`, blob: blob() }));
      assert.equal((await s.push(batch)).status, 204);
    }
    const ids = (await s.list()).map((e) => e.id);
    assert.equal(ids.length, MAX_UNLOCK_EVENTS);
    assert.equal(ids[0], `e${total - 1}`);
    assert.equal(ids.at(-1), 'e25');
  });

  t('mỗi tài khoản chỉ thấy lịch sử của mình; cần đăng nhập; xóa tài khoản thì xóa lịch sử', async (s) => {
    await s.push([{ id: 'e1', blob: blob() }]);
    const b = await s.enter('/auth/register', 'nguoi.khac');
    assert.deepEqual(await s.list(b.accessToken), []);
    await s.push([{ id: 'e1', blob: blob(5) }], b.accessToken);
    assert.equal(fromBase64((await s.list())[0].blob)[0], 7, 'cùng id ở tài khoản khác không đụng nhau');
    assert.equal((await s.call('GET', '/v2/unlock-events')).status, 401);
    assert.equal((await s.call('POST', '/v2/unlock-events', { body: { events: [] } })).status, 401);

    assert.equal((await s.call('DELETE', '/account', { token: s.a.accessToken, body: { authKey: AUTH } })).status, 204);
    assert.deepEqual(await s.store.unlockEvents(s.a.accountId, 10), []);
    assert.equal((await s.list(b.accessToken)).length, 1);
  });

  t('từ chối yêu cầu sai hoặc quá lớn', async (s) => {
    const bad = [
      [], 'x', undefined,
      Array.from({ length: MAX_UNLOCK_PUSH + 1 }, (_, i) => ({ id: `e${i}`, blob: blob() })),
      [{ id: 'có dấu', blob: blob() }], [{ id: 'e', blob: '***' }], [{ id: 'e', blob: blob(1, 10) }], [null],
    ];
    for (const events of bad) assert.equal((await s.push(events)).status, 400, JSON.stringify(events)?.slice(0, 60));
    assert.equal((await s.push([{ id: 'e', blob: blob(1, MAX_UNLOCK_BYTES + 1) }])).status, 413);
    assert.deepEqual(await s.list(), []);
  });

  t('đăng nhập thiết bị mới thì dọn dòng thiết bị đã gỡ hoặc hết hạn', async (s) => {
    const second = await s.enter('/auth/login', 'minh.van');
    assert.equal((await s.call('POST', '/auth/logout', { token: second.accessToken })).status, 204);
    assert.ok(await s.store.deviceById(second.deviceId), 'đã gỡ nhưng chưa dọn');
    const third = await s.enter('/auth/login', 'minh.van');
    assert.equal(await s.store.deviceById(second.deviceId), null);
    assert.ok(await s.store.deviceById(s.a.deviceId), 'thiết bị còn hạn được giữ');
    s.clock.t += REFRESH_TTL + 1;
    await s.enter('/auth/login', 'minh.van');
    assert.equal(await s.store.deviceById(s.a.deviceId), null);
    assert.equal(await s.store.deviceById(third.deviceId), null);
  });
}

test('bản sao lưu R2 không gồm lịch sử mở khóa', async () => {
  const db = sqliteD1();
  const s = await setup(new D1Store(db));
  await s.push([{ id: 'su-kien-rieng', blob: blob() }]);
  assert.ok(!JSON.stringify(await createBackup(db, new Date(0))).includes('su-kien-rieng'));
});
