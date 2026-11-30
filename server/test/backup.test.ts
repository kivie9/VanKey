// Sao lưu D1 rồi khôi phục vào một database trống: dữ liệu phải giống từng byte.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { MAX_SQL_BYTES, backupKey, createBackup, restoreStatements, runBackup } from '../src/backup.ts';
import type { Backup } from '../src/backup.ts';
import type { D1Like } from '../src/d1_store.ts';
import { sqliteD1 } from './sqlite_d1.ts';

const NOW = new Date('2026-11-30T18:00:00.000Z');

const bytes = (n: number, seed: number) => Uint8Array.from({ length: n }, (_, i) => (i * 31 + seed + (i >> 8)) & 255);

// Chuỗi dài hơn giới hạn một câu lệnh, có dấu nháy, xuống dòng, tiếng Việt và ký tự ngoài mặt phẳng cơ bản.
const HEADER = `{"ghiChu":"nháy ' đơn; DROP TABLE users; --\n tiếng Việt 😀","dai":"${"'ữ😀".repeat(15_000)}"}`;

async function seeded(): Promise<D1Like> {
  const db = sqliteD1();
  const run = (sql: string, ...v: unknown[]) => db.prepare(sql).bind(...v).run();
  await run('INSERT INTO users (id, username, salt, pw_hash, created_at, kdf_iter, terms_version, terms_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    'u1', "o'brien", bytes(16, 1), bytes(32, 2), 1000, 5000, '2026-11-27', 1000);
  await run('INSERT INTO users (id, username, salt, pw_hash, created_at) VALUES (?, ?, ?, ?, ?)', 'u2', 'khac', null, null, 2000);
  await run('INSERT INTO vault_meta (user_id, vault_id, header, header_version, key_epoch, seq) VALUES (?, ?, ?, ?, ?, ?)', 'u1', 'v1', HEADER, 3, 1, 9);
  const record = 'INSERT INTO vault_records (user_id, record_id, rev, seq, blob, updated_at) VALUES (?, ?, ?, ?, ?, ?)';
  await run(record, 'u1', 'nho', 1, 1, bytes(552, 3), 10);
  await run(record, 'u1', 'lon-nhat', 4, 9, bytes(256 * 1024, 4), 11); // đúng giới hạn của máy chủ
  await run(record, 'u1', 'vua-het-mot-manh', 1, 2, bytes(16_000, 5), 12);
  await run('INSERT INTO devices (id, user_id, name, refresh_hash, created_at, last_seen, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
    'd1', 'u1', 'Điện thoại bí mật', 'refresh-hash-bi-mat', 1, 1, 99);
  await run('INSERT INTO attempts (key, count, locked_until, updated_at) VALUES (?, ?, ?, ?)', 'ip:203.0.113.7', 3, 0, 1);
  return db;
}

test('sao lưu bỏ thiết bị và bộ đếm có IP', async () => {
  const text = JSON.stringify(await createBackup(await seeded(), NOW));
  assert.ok(!text.includes('refresh-hash-bi-mat'));
  assert.ok(!text.includes('203.0.113.7'));
  assert.ok(!text.includes('Điện thoại bí mật'));
});

test('khôi phục vào database trống cho lại đúng từng byte; mỗi câu lệnh nằm trong giới hạn của D1', async () => {
  const source = await seeded();
  const backup = JSON.parse(JSON.stringify(await createBackup(source, NOW))) as Backup;
  const statements = restoreStatements(backup);
  for (const s of statements) assert.ok(new TextEncoder().encode(s).length <= MAX_SQL_BYTES);
  assert.ok(statements.length > 20, 'giá trị lớn phải được chia thành nhiều câu lệnh');

  const target = sqliteD1();
  for (const s of statements) await target.prepare(s).run();
  assert.deepEqual((await createBackup(target, NOW)).tables, backup.tables);

  // BLOB phải còn kiểu blob sau khi nối bằng nhiều câu lệnh, chuỗi vẫn là text.
  const types = await target.prepare("SELECT typeof(blob) AS t, length(blob) AS n FROM vault_records WHERE record_id = 'lon-nhat'").first<{ t: string; n: number }>();
  assert.deepEqual({ ...types }, { t: 'blob', n: 256 * 1024 });
  const meta = await target.prepare('SELECT header, typeof(header) AS t FROM vault_meta').first<{ header: string; t: string }>();
  assert.equal(meta?.t, 'text');
  assert.equal(meta?.header, HEADER);
});

test('khôi phục không ghi đè dữ liệu đang có', async () => {
  const db = await seeded();
  const [first] = restoreStatements(await createBackup(db, NOW));
  await assert.rejects(async () => db.prepare(first).run(), /UNIQUE|constraint/i);
});

test('từ chối file không phải bản sao lưu hoặc có tên cột lạ', () => {
  assert.throws(() => restoreStatements({} as Backup), /không phải file sao lưu/);
  const bad = { format: 'vankey-d1-backup', version: 1, createdAt: '', tables: { users: [{ 'id) VALUES (1); --': 'x' }], vault_meta: [], vault_records: [] } };
  assert.throws(() => restoreStatements(bad as unknown as Backup), /tên cột không hợp lệ/);
  assert.throws(() => restoreStatements({ ...bad, version: 2 } as unknown as Backup), /chưa hỗ trợ/);
});

test('runBackup ghi một file có tên theo thời gian vào bucket', async () => {
  const objects = new Map<string, string>();
  const done = await runBackup(await seeded(), { put: async (k, v) => void objects.set(k, v) }, NOW);
  assert.equal(done.key, 'd1/vankey-2026-11-30T18-00-00Z.json');
  assert.equal(done.key, backupKey(NOW));
  assert.deepEqual(done.rows, { users: 2, vault_meta: 1, vault_records: 3 });
  assert.equal((JSON.parse(objects.get(done.key)!) as Backup).createdAt, NOW.toISOString());
});
