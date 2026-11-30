// Sao lưu D1 vào R2 mỗi ngày (Cron Trigger) và dựng lại câu lệnh SQL để khôi phục.
//
// Chỉ lấy tài khoản và kho (đã mã hóa từ máy người dùng). KHÔNG lấy `devices` (hash refresh token, tên thiết bị)
// và `attempts` (có địa chỉ IP): khôi phục xong thì các thiết bị đăng nhập lại.
import { fromBase64, toBase64 } from './util.ts';
import type { D1Like } from './d1_store.ts';

export const BACKUP_FORMAT = 'vankey-d1-backup';
export const BACKUP_VERSION = 1;
export const BACKUP_PREFIX = 'd1/';

/** Theo thứ tự khôi phục: `users` trước vì hai bảng sau tham chiếu tới nó. */
const TABLES = ['users', 'vault_meta', 'vault_records'] as const;
type TableName = (typeof TABLES)[number];

/** Cột để tìm lại đúng một dòng khi phải ghi một giá trị lớn thành nhiều câu lệnh. */
const PRIMARY_KEY: Record<TableName, string[]> = {
  users: ['id'],
  vault_meta: ['user_id'],
  vault_records: ['user_id', 'record_id'],
};

/** Giá trị trong file sao lưu: BLOB được ghi thành `{b64}`. */
type Value = null | number | string | { b64: string };
type Row = Record<string, Value>;

export interface Backup {
  format: typeof BACKUP_FORMAT;
  version: number;
  createdAt: string;
  tables: Record<TableName, Row[]>;
}

/** Phần của R2 mà ta dùng. */
export interface R2Like {
  put(key: string, value: string, options?: { httpMetadata?: { contentType?: string } }): Promise<unknown>;
}

function encodeValue(v: unknown): Value {
  if (v === null || v === undefined) return null;
  if (typeof v === 'number' || typeof v === 'string') return v;
  if (v instanceof Uint8Array) return { b64: toBase64(v) };
  if (v instanceof ArrayBuffer) return { b64: toBase64(new Uint8Array(v)) };
  if (Array.isArray(v)) return { b64: toBase64(new Uint8Array(v as number[])) }; // D1 trả BLOB dạng mảng số
  throw new Error(`kiểu dữ liệu không sao lưu được: ${typeof v}`);
}

/** Đọc cả ba bảng trong MỘT lượt `batch` (một giao dịch), để các bảng khớp nhau. */
export async function createBackup(db: D1Like, now: Date): Promise<Backup> {
  const results = await db.batch(TABLES.map((t) => db.prepare(`SELECT * FROM ${t}`)));
  const tables = {} as Backup['tables'];
  TABLES.forEach((name, i) => {
    const rows = results[i]?.results as Record<string, unknown>[] | undefined;
    if (!rows) throw new Error(`không đọc được bảng ${name}`);
    tables[name] = rows.map((r) => Object.fromEntries(Object.entries(r).map(([k, v]) => [k, encodeValue(v)])));
  });
  return { format: BACKUP_FORMAT, version: BACKUP_VERSION, createdAt: now.toISOString(), tables };
}

/** Ví dụ `d1/vankey-2026-11-30T18-00-00Z.json`: sắp theo tên là sắp theo thời gian. */
export const backupKey = (now: Date) => `${BACKUP_PREFIX}vankey-${now.toISOString().slice(0, 19).replaceAll(':', '-')}Z.json`;

export async function runBackup(db: D1Like, bucket: R2Like, now: Date): Promise<{ key: string; rows: Record<string, number>; chars: number }> {
  const backup = await createBackup(db, now);
  const body = JSON.stringify(backup);
  const key = backupKey(now);
  await bucket.put(key, body, { httpMetadata: { contentType: 'application/json' } });
  return { key, rows: Object.fromEntries(TABLES.map((t) => [t, backup.tables[t].length])), chars: body.length };
}

// ---- Khôi phục ----

/** D1 giới hạn mỗi câu lệnh SQL khoảng 100 KB. Giá trị dài hơn được ghi dần bằng nhiều câu lệnh. */
export const MAX_SQL_BYTES = 90_000;
const BLOB_CHUNK = 16_000; // byte → 32 000 ký tự hex
const TEXT_CHUNK = 8_000; // ký tự → tối đa 32 000 byte UTF-8

const IDENTIFIER = /^[a-z_][a-z0-9_]*$/;

const quote = (s: string) => `'${s.replaceAll("'", "''")}'`;
const hex = (b: Uint8Array) => `X'${Array.from(b, (x) => x.toString(16).padStart(2, '0')).join('')}'`;

/** Chia một giá trị thành các mảnh SQL; mảnh đầu dùng trong INSERT, các mảnh sau được nối thêm. */
function literals(v: Value): { parts: string[]; blob: boolean } {
  if (v === null) return { parts: ['NULL'], blob: false };
  if (typeof v === 'number') {
    if (!Number.isFinite(v)) throw new Error('số không hợp lệ trong file sao lưu');
    return { parts: [String(v)], blob: false };
  }
  if (typeof v === 'string') {
    if (v.includes('\0')) throw new Error('chuỗi chứa ký tự NUL');
    const chars = Array.from(v); // không cắt đôi ký tự ngoài mặt phẳng cơ bản
    const parts: string[] = [];
    for (let i = 0; i === 0 || i < chars.length; i += TEXT_CHUNK) parts.push(quote(chars.slice(i, i + TEXT_CHUNK).join('')));
    return { parts, blob: false };
  }
  const bytes = fromBase64(v.b64); // base64 hỏng thì atob ném lỗi
  const parts: string[] = [];
  for (let i = 0; i === 0 || i < bytes.length; i += BLOB_CHUNK) parts.push(hex(bytes.subarray(i, i + BLOB_CHUNK)));
  return { parts, blob: true };
}

/**
 * Câu lệnh SQL khôi phục vào một database **trống** đã chạy đủ migration. Chỉ dùng INSERT: database còn dữ liệu
 * trùng khóa thì báo lỗi, không ghi đè.
 */
export function restoreStatements(backup: Backup): string[] {
  if (backup?.format !== BACKUP_FORMAT) throw new Error('không phải file sao lưu của VanKey');
  if (backup.version !== BACKUP_VERSION) throw new Error(`phiên bản sao lưu ${backup.version} chưa hỗ trợ`);
  const out: string[] = [];
  for (const table of TABLES) {
    const rows = backup.tables?.[table];
    if (!Array.isArray(rows)) throw new Error(`file sao lưu thiếu bảng ${table}`);
    for (const row of rows) {
      const columns = Object.keys(row);
      if (!columns.every((c) => IDENTIFIER.test(c))) throw new Error('tên cột không hợp lệ');
      const values = columns.map((c) => literals(row[c]));
      // Nhiều cột lớn trong một dòng cũng không được làm câu INSERT quá dài: cột nào cũng chỉ đặt mảnh đầu.
      out.push(`INSERT INTO ${table} (${columns.join(', ')}) VALUES (${values.map((v) => v.parts[0]).join(', ')});`);
      const where = PRIMARY_KEY[table]
        .map((k) => {
          const v = row[k];
          if (typeof v !== 'string') throw new Error(`thiếu khóa ${table}.${k}`);
          return `${k} = ${quote(v)}`;
        })
        .join(' AND ');
      columns.forEach((column, i) => {
        const { parts, blob } = values[i];
        for (const part of parts.slice(1)) {
          // Nối BLOB bằng || cho kết quả kiểu TEXT cùng các byte đó; CAST đưa về BLOB.
          const joined = blob ? `CAST(${column} || ${part} AS BLOB)` : `${column} || ${part}`;
          out.push(`UPDATE ${table} SET ${column} = ${joined} WHERE ${where};`);
        }
      });
    }
  }
  const tooLong = out.find((s) => new TextEncoder().encode(s).length > MAX_SQL_BYTES);
  if (tooLong) throw new Error('có câu lệnh SQL dài hơn giới hạn của D1');
  return out;
}
