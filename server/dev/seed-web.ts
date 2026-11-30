// Tạo tài khoản thử `demo.web` trên server local và tải lên kho mẫu (app/test/vectors/web-v1.json) theo từng mục,
// để xem bản web mà không cần app.
//   node dev/serve.ts 8787        (cửa sổ khác)
//   node dev/seed-web.ts [http://127.0.0.1:8787]
// Mật khẩu = `vault.passphraseNfd` trong file vector (dùng chung cho tài khoản và kho). Dữ liệu thử, không phải bí mật thật.
import { readFileSync } from 'node:fs';
import { argon2id } from '../web/src/core/argon2.ts';
import { deriveAuthKey } from '../web/src/core/auth.ts';
import { fromB64, fromUtf8, randomBytes, toB64, utf8 } from '../web/src/core/bytes.ts';
import { aeadSeal, hkdfSha256 } from '../web/src/core/crypto.ts';
import { UNLOCK_KEY_INFO } from '../web/src/core/unlock-log.ts';
import { deriveRecordKey, META_ID, sealRecord } from '../web/src/core/records.ts';
import type { RecordContent } from '../web/src/core/records.ts';
import { decryptPayload, parseVault, unwrapWithPassphrase } from '../web/src/core/vault.ts';

const base = process.argv[2] ?? 'http://127.0.0.1:8787';
const v = JSON.parse(readFileSync(new URL('../../app/test/vectors/web-v1.json', import.meta.url), 'utf8'));
const username = 'demo.web';
const authKey = await deriveAuthKey(username, v.vault.passphraseNfd, argon2id);

async function post(path: string, body: unknown, token?: string): Promise<any> {
  const headers: Record<string, string> = { 'content-type': 'application/json' };
  if (token) headers.authorization = `Bearer ${token}`;
  const r = await fetch(`${base}${path}`, { method: 'POST', headers, body: JSON.stringify(body) });
  if (!r.ok) throw new Error(`${path} lỗi ${r.status}: ${await r.text()}`);
  return r.status === 204 ? undefined : r.json();
}

const s = await post('/auth/register', { username, authKey, deviceName: 'seed', registerCode: process.env.REGISTER_CODE ?? '', termsVersion: '2026-11-27' });

const file = fromB64(v.vault.fileB64);
const parsed = parseVault(file);
const vaultKey = await unwrapWithPassphrase(parsed, v.vault.passphraseNfd, argon2id);
const payload = decryptPayload(parsed, vaultKey);
const header = JSON.parse(fromUtf8(file.subarray(12, 12 + new DataView(file.buffer, file.byteOffset).getUint32(8))));
await post('/v2/vault', { header }, s.accessToken);

const { items = [], tombstones = [], ...meta } = payload;
const contents: [string, RecordContent][] = [
  ...items.map((i): [string, RecordContent] => [i.id, { item: i }]),
  ...(tombstones as { id: string }[]).map((t): [string, RecordContent] => [t.id, { tombstone: t }]),
  [META_ID, { meta }],
];
const key = await deriveRecordKey(vaultKey);
const changes = contents.map(([id, c]) => ({ id, expectedRev: 0, blob: toB64(sealRecord(key, parsed.vaultId, id, 1, c)) }));
for (let i = 0; i < changes.length; i += 20) await post('/v2/records', { keyEpoch: 1, changes: changes.slice(i, i + 20) }, s.accessToken);

const unlockKey = await hkdfSha256(vaultKey, new Uint8Array(0), utf8(UNLOCK_KEY_INFO));
const events = [
  { at: new Date(Date.now() - 3600_000).toISOString(), device: 'phone', name: 'Android', method: 'password', ok: false },
  { at: new Date(Date.now() - 3590_000).toISOString(), device: 'phone', name: 'Android', method: 'password', ok: true },
  { at: new Date(Date.now() - 60_000).toISOString(), device: 'pc', name: 'Windows', method: 'biometric', ok: true },
].map((e, i) => {
  const id = `seed-${i}`;
  const nonce = randomBytes(24);
  const sealed = aeadSeal(unlockKey, nonce, utf8(JSON.stringify(e)), utf8(`${UNLOCK_KEY_INFO}|${parsed.vaultId}|${id}|0`));
  return { id, blob: toB64(new Uint8Array([...nonce, ...sealed])) };
});
await post('/v2/unlock-events', { events }, s.accessToken);

console.log(`Đã tạo ${username} với kho mẫu (${changes.length} bản ghi). Mở ${base}/app/`);
