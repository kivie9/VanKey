// Đồng bộ theo từng mục. Mỗi test chạy trên cả MemoryStore lẫn D1Store (SQLite thật).
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { D1Store } from '../src/d1_store.ts';
import { createHandler, MAX_ACCOUNT_BYTES, MAX_CHANGES, MAX_RECORD_BYTES, PAGE_BYTES, PAGE_RECORDS, TERMS_VERSION } from '../src/handler.ts';
import { MemoryStore } from '../src/memory_store.ts';
import type { Store } from '../src/store.ts';
import { fromBase64, toBase64 } from '../src/util.ts';
import { sqliteD1 } from './sqlite_d1.ts';

const authKey = (seed = 1) => toBase64(new Uint8Array(32).fill(seed));
const header = (vaultId = 'vault-1', extra: Record<string, unknown> = {}) => ({ vaultId, keyslots: [{ id: 's1' }], ...extra });
const blob = (fill = 7, n = 64) => toBase64(new Uint8Array(n).fill(fill));

async function setup(store: Store) {
  const handler = createHandler({ store, config: { tokenSecret: 'x'.repeat(40) } });
  const call = async (method: string, path: string, o: { body?: unknown; token?: string; headers?: Record<string, string> } = {}) => {
    const headers: Record<string, string> = { 'cf-connecting-ip': '198.51.100.250', ...(o.headers ?? {}) };
    if (o.token) headers.authorization = `Bearer ${o.token}`;
    const res = await handler(new Request(`http://x${path}`, { method, headers, body: o.body === undefined ? undefined : JSON.stringify(o.body) }));
    const text = await res.text();
    return { status: res.status, body: (text ? JSON.parse(text) : null) as any };
  };
  const account = async (username: string) => {
    const r = await call('POST', '/auth/register', { body: { termsVersion: TERMS_VERSION, username, authKey: authKey(), deviceName: 'A' } });
    assert.equal(r.status, 200);
    return r.body as { accessToken: string; accountId: string };
  };
  const a = await account('minh.van');
  const token = a.accessToken;
  const create = () => call('POST', '/v2/vault', { token, body: { header: header() } });
  const push = (changes: { id: string; expectedRev: number; blob: string }[], keyEpoch = 1) => call('POST', '/v2/records', { token, body: { keyEpoch, changes } });
  const pull = (since = 0, limit?: number) => call('GET', `/v2/changes?since=${since}${limit ? `&limit=${limit}` : ''}`, { token });
  return { store, call, account, a, token, create, push, pull };
}

for (const [name, make] of [['bộ nhớ', () => new MemoryStore()], ['D1', () => new D1Store(sqliteD1())]] as [string, () => Store][]) {
  const t = (title: string, body: (s: Awaited<ReturnType<typeof setup>>) => Promise<void>) => test(`kho (${name}): ${title}`, async () => body(await setup(make())));

  t('chưa có kho → 404; tạo một lần; tạo lần nữa → 409', async (s) => {
    for (const path of ['/v2/vault', '/v2/changes?since=0']) assert.equal((await s.call('GET', path, { token: s.token })).status, 404);
    assert.equal((await s.push([{ id: 'a', expectedRev: 0, blob: blob() }])).status, 404);
    assert.equal((await s.create()).status, 200);
    assert.equal((await s.create()).status, 409);
    const v = await s.call('GET', '/v2/vault', { token: s.token });
    assert.deepEqual(v.body, { vaultId: 'vault-1', header: header(), headerVersion: 1, keyEpoch: 1, seq: 0 });
  });

  t('ghi rồi đọc lại đúng byte; chỉ trả phần đổi sau `since`', async (s) => {
    await s.create();
    const bytes = toBase64(new Uint8Array(300).map((_, i) => i % 256));
    const w = await s.push([{ id: 'a', expectedRev: 0, blob: bytes }, { id: 'b', expectedRev: 0, blob: blob(2) }]);
    assert.deepEqual(w.body.results, [{ id: 'a', ok: true, rev: 1 }, { id: 'b', ok: true, rev: 1 }]);
    const all = await s.pull();
    assert.deepEqual(all.body.records.map((r: any) => [r.id, r.rev]), [['a', 1], ['b', 1]]);
    assert.deepEqual(fromBase64(all.body.records[0].blob), fromBase64(bytes));
    assert.equal(all.body.more, false);

    const since = all.body.next;
    assert.deepEqual((await s.pull(since)).body.records, []);
    assert.equal((await s.pull(since)).body.next, since);
    await s.push([{ id: 'a', expectedRev: 1, blob: blob(9) }]);
    const delta = await s.pull(since);
    assert.deepEqual(delta.body.records.map((r: any) => [r.id, r.rev]), [['a', 2]]);
    assert.ok(delta.body.next > since);
  });

  t('phiên bản lệch thì không ghi đè; các dòng khác trong cùng yêu cầu vẫn ghi', async (s) => {
    await s.create();
    await s.push([{ id: 'a', expectedRev: 0, blob: blob(1) }]);
    await s.push([{ id: 'a', expectedRev: 1, blob: blob(2) }]);
    const w = await s.push([
      { id: 'a', expectedRev: 1, blob: blob(3) }, // cũ
      { id: 'b', expectedRev: 0, blob: blob(4) }, // mới
      { id: 'c', expectedRev: 5, blob: blob(5) }, // dòng không tồn tại
    ]);
    assert.deepEqual(w.body.results, [{ id: 'a', ok: false, rev: 2 }, { id: 'b', ok: true, rev: 1 }, { id: 'c', ok: false, rev: 0 }]);
    assert.equal((await s.push([{ id: 'a', expectedRev: 0, blob: blob(6) }])).body.results[0].ok, false, 'tạo mới khi đã có');
    const rows = (await s.pull()).body.records;
    assert.deepEqual(rows.map((r: any) => [r.id, r.rev, fromBase64(r.blob)[0]]), [['a', 2, 2], ['b', 1, 4]]);
  });

  t('hai máy ghi cùng một dòng cùng lúc: đúng một máy thắng', async (s) => {
    await s.create();
    await s.push([{ id: 'a', expectedRev: 0, blob: blob(1) }]);
    const [x, y] = await Promise.all([s.push([{ id: 'a', expectedRev: 1, blob: blob(2) }]), s.push([{ id: 'a', expectedRev: 1, blob: blob(3) }])]);
    assert.deepEqual([x.body.results[0].ok, y.body.results[0].ok].sort(), [false, true]);
  });

  t('phân trang theo seq không sót dòng, kể cả khi có ghi xen giữa hai trang', async (s) => {
    await s.create();
    const ids = Array.from({ length: 45 }, (_, i) => `r${i}`);
    for (let i = 0; i < ids.length; i += MAX_CHANGES) await s.push(ids.slice(i, i + MAX_CHANGES).map((id) => ({ id, expectedRev: 0, blob: blob() })));
    const seen = new Map<string, number>();
    let since = 0;
    for (let page = 0; ; page++) {
      const p = (await s.pull(since, 10)).body;
      for (const r of p.records) seen.set(r.id, r.rev);
      since = p.next;
      // Sau trang đầu, sửa một dòng đã đọc: nó phải xuất hiện lại ở trang sau với phiên bản mới.
      if (page === 0) await s.push([{ id: 'r0', expectedRev: 1, blob: blob(8) }]);
      if (!p.more) break;
    }
    assert.equal(seen.size, 45);
    assert.equal(seen.get('r0'), 2);
  });

  t('một trang dừng theo cả số dòng và số byte', async (s) => {
    await s.create();
    const big = blob(1, MAX_RECORD_BYTES);
    for (let i = 0; i < 12; i += 4) await s.push([0, 1, 2, 3].map((k) => ({ id: `big${i + k}`, expectedRev: 0, blob: big })).slice(0, 4));
    const first = (await s.pull()).body;
    assert.equal(first.records.length, Math.floor(PAGE_BYTES / MAX_RECORD_BYTES));
    assert.equal(first.more, true);
    assert.ok(PAGE_RECORDS >= first.records.length);
  });

  t('từ chối yêu cầu sai: id, trùng id, blob quá ngắn hoặc quá lớn, quá nhiều thay đổi, since âm', async (s) => {
    await s.create();
    const bad = async (changes: any[], status = 400) => assert.equal((await s.push(changes)).status, status, JSON.stringify(changes).slice(0, 80));
    await bad([]);
    await bad([{ id: '../x', expectedRev: 0, blob: blob() }]);
    await bad([{ id: 'a', expectedRev: 0, blob: blob() }, { id: 'a', expectedRev: 0, blob: blob() }]);
    await bad([{ id: 'a', expectedRev: -1, blob: blob() }]);
    await bad([{ id: 'a', expectedRev: 0, blob: blob(1, 40) }]);
    await bad([{ id: 'a', expectedRev: 0, blob: '***' }]);
    await bad([null]);
    await bad([{ id: 'a', expectedRev: 0, blob: blob(1, MAX_RECORD_BYTES + 1) }], 413);
    await bad(Array.from({ length: MAX_CHANGES + 1 }, (_, i) => ({ id: `x${i}`, expectedRev: 0, blob: blob() })));
    assert.equal((await s.call('GET', '/v2/changes?since=-1', { token: s.token })).status, 400);
    assert.deepEqual((await s.pull()).body.records, [], 'yêu cầu bị từ chối thì không ghi gì');
  });

  t('keyEpoch lệch thì từ chối cả yêu cầu', async (s) => {
    await s.create();
    const r = await s.push([{ id: 'a', expectedRev: 0, blob: blob() }], 2);
    assert.equal(r.status, 409);
    assert.equal(r.body.error, 'key_epoch');
  });

  t('hạn mức dung lượng mỗi tài khoản; sửa dòng có sẵn không bị tính hai lần', async (s) => {
    await s.create();
    const big = blob(1, MAX_RECORD_BYTES);
    const fit = Math.floor(MAX_ACCOUNT_BYTES / MAX_RECORD_BYTES);
    for (let i = 0; i < fit; i++) assert.equal((await s.push([{ id: `f${i}`, expectedRev: 0, blob: big }])).status, 200);
    const over = await s.push([{ id: 'over', expectedRev: 0, blob: big }]);
    assert.equal(over.status, 413);
    assert.equal(over.body.error, 'quota');
    assert.equal((await s.push([{ id: 'f0', expectedRev: 1, blob: big }])).body.results[0].ok, true);
  });

  t('header: tạo sai bị từ chối; đổi phải đúng phiên bản và đúng kho', async (s) => {
    for (const h of [undefined, {}, { vaultId: 'v' }, { vaultId: 'v', keyslots: [] }, [header()]]) {
      assert.equal((await s.call('POST', '/v2/vault', { token: s.token, body: { header: h } })).status, 400);
    }
    await s.create();
    const put = (h: unknown, ifMatch?: string) => s.call('PUT', '/v2/vault/header', { token: s.token, body: { header: h }, headers: ifMatch ? { 'if-match': ifMatch } : {} });
    assert.equal((await put(header())).status, 428);
    assert.equal((await put(header('kho-khac'), '"h1"')).status, 400);
    assert.equal((await put(header('vault-1', { slotsRev: 1 }), '"h1"')).body.headerVersion, 2);
    assert.equal((await put(header('vault-1', { slotsRev: 2 }), '"h1"')).status, 409);
    assert.equal((await s.call('GET', '/v2/vault', { token: s.token })).body.header.slotsRev, 1);
    assert.equal((await s.pull()).body.headerVersion, 2);
  });

  t('kho của mỗi tài khoản tách biệt; xóa tài khoản xóa sạch kho', async (s) => {
    await s.create();
    await s.push([{ id: 'a', expectedRev: 0, blob: blob(1) }]);
    const b = await s.account('kia.nguyen');
    assert.equal((await s.call('GET', '/v2/changes?since=0', { token: b.accessToken })).status, 404);
    await s.call('POST', '/v2/vault', { token: b.accessToken, body: { header: header('vault-2') } });
    assert.deepEqual((await s.call('GET', '/v2/changes?since=0', { token: b.accessToken })).body.records, []);

    assert.equal((await s.call('DELETE', '/account', { token: s.token, body: { authKey: authKey() } })).status, 204);
    assert.equal(await s.store.getVaultMeta(s.a.accountId), null);
    assert.deepEqual(await s.store.changesSince(s.a.accountId, 0, 10), []);
  });

  t('đường dẫn kiểu cũ trả 426 và không trả dữ liệu; thiếu token thì 401', async (s) => {
    for (const m of ['GET', 'PUT']) {
      const r = await s.call(m, '/vault', { token: s.token });
      assert.equal(r.status, 426);
      assert.equal(r.body.error, 'upgrade_required');
    }
    assert.equal((await s.call('GET', '/v2/vault')).status, 401);
  });
}
