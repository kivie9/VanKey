// Bảng route và các hàm kiểm tra thân yêu cầu (không cần store).
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHandler, matchPath, MAX_CHANGES, parseChanges, parseUnlockEvents, TERMS_VERSION } from '../src/handler.ts';
import { MemoryStore } from '../src/memory_store.ts';
import { toBase64 } from '../src/util.ts';

const blob = (n = 64) => toBase64(new Uint8Array(n).fill(3));

test('matchPath: khớp đúng, khớp tiền tố, không khớp', () => {
  assert.equal(matchPath('/devices', '/devices'), '');
  assert.equal(matchPath('/devices', '/devices/x'), null);
  assert.equal(matchPath('/devices/', '/devices/abc'), 'abc');
  assert.equal(matchPath('/devices/', '/devices'), null);
  assert.equal(matchPath('/v2/vault', '/v2/vault/header'), null);
});

test('parseChanges: nhận thay đổi hợp lệ, từ chối id trùng, rỗng, quá nhiều', () => {
  const ok = parseChanges({ keyEpoch: 1, changes: [{ id: 'a', expectedRev: 0, blob: blob() }, { id: 'b', expectedRev: 2, blob: blob() }] });
  assert.ok(!(ok instanceof Response));
  assert.deepEqual(ok.ids, ['a', 'b']);
  assert.equal(ok.total, 128);

  const dup = parseChanges({ keyEpoch: 1, changes: [{ id: 'a', expectedRev: 0, blob: blob() }, { id: 'a', expectedRev: 0, blob: blob() }] });
  assert.ok(dup instanceof Response && dup.status === 400);
  const empty = parseChanges({ keyEpoch: 1, changes: [] });
  assert.ok(empty instanceof Response && empty.status === 400);
  const many = parseChanges({ keyEpoch: 1, changes: Array.from({ length: MAX_CHANGES + 1 }, (_, i) => ({ id: `r${i}`, expectedRev: 0, blob: blob() })) });
  assert.ok(many instanceof Response && many.status === 400);
  const noEpoch = parseChanges({ changes: [{ id: 'a', expectedRev: 0, blob: blob() }] });
  assert.ok(noEpoch instanceof Response && noEpoch.status === 400);
});

test('parseUnlockEvents: id phải hợp lệ, blob đủ dài', () => {
  const ok = parseUnlockEvents({ events: [{ id: 'e1', blob: blob() }] });
  assert.ok(Array.isArray(ok) && ok.length === 1);
  const badId = parseUnlockEvents({ events: [{ id: 'có dấu', blob: blob() }] });
  assert.ok(badId instanceof Response && badId.status === 400);
  const tiny = parseUnlockEvents({ events: [{ id: 'e1', blob: blob(4) }] });
  assert.ok(tiny instanceof Response && tiny.status === 400);
});

test('định tuyến: 401 trước khi xét phương thức, 404 cho phương thức sai và đường dẫn lạ, 426 cho /vault', async () => {
  const handler = createHandler({ store: new MemoryStore(), config: { tokenSecret: 'x'.repeat(40) }, now: () => 1_800_000_000 });
  const call = async (method: string, path: string, token?: string, body?: unknown) => {
    const headers: Record<string, string> = { 'cf-connecting-ip': '198.51.100.9' };
    if (token) headers.authorization = `Bearer ${token}`;
    return handler(new Request(`http://x${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) }));
  };
  // Chưa đăng nhập: đường dẫn cần đăng nhập luôn trả 401, kể cả phương thức sai hay đường dẫn /v2/ chưa có.
  for (const [m, p] of [['GET', '/v2/vault'], ['DELETE', '/v2/vault'], ['GET', '/v2/khong-co'], ['GET', '/devices/abc'], ['GET', '/vault']]) {
    assert.equal((await call(m, p)).status, 401, `${m} ${p}`);
  }
  assert.equal((await call('GET', '/khong-co')).status, 404);
  assert.equal((await call('POST', '/')).status, 404);

  const reg = await call('POST', '/auth/register', undefined, { termsVersion: TERMS_VERSION, username: 'route.test', authKey: toBase64(new Uint8Array(32).fill(1)), deviceName: 'A' });
  assert.equal(reg.status, 200);
  const { accessToken } = (await reg.json()) as { accessToken: string };
  assert.equal((await call('DELETE', '/v2/vault', accessToken)).status, 404);
  assert.equal((await call('GET', '/v2/khong-co', accessToken)).status, 404);
  assert.equal((await call('GET', '/devices/abc', accessToken)).status, 404);
  assert.equal((await call('GET', '/vault', accessToken)).status, 426);
  assert.equal((await call('POST', '/vault/', accessToken)).status, 426);
  assert.equal((await call('GET', '/devices/', accessToken)).status, 200); // dấu / cuối bị bỏ: là GET /devices
});
