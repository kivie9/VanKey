// Bản ghi của đồng bộ theo từng mục (`docs/technical/sync.md` mục 2). Khớp `app/lib/core/vault/record_codec.dart`.
import { buf, fromUtf8, randomBytes, utf8, wipe } from './bytes.ts';
import { AEAD_NONCE, AEAD_TAG, aeadOpen, aeadSeal, hkdfSha256 } from './crypto.ts';
import { VaultError } from './errors.ts';
import { SUPPORTED_SCHEMA } from './vault.ts';
import type { Item, VaultPayload } from './vault.ts';

export const RECORD_KEY_INFO = 'vankey/record/v1';
export const META_ID = 'meta';
const PADDING_BLOCK = 512;

/** Nội dung một bản ghi: đúng một trong `item`, `tombstone`, `meta`. */
export interface RecordContent {
  item?: Item;
  tombstone?: { id: string; [k: string]: unknown };
  meta?: { schema?: number; groups?: string[]; [k: string]: unknown };
}

export const deriveRecordKey = (vaultKey: Uint8Array) => hkdfSha256(vaultKey, new Uint8Array(0), utf8(RECORD_KEY_INFO));

const aadText = (vaultId: string, recordId: string, keyEpoch: number) => `${RECORD_KEY_INFO}|${vaultId}|${recordId}|${keyEpoch}`;

/** Chỉ dùng cho test và tạo dữ liệu thử: bản web không ghi kho. */
export function sealRecord(recordKey: Uint8Array, vaultId: string, recordId: string, keyEpoch: number, content: RecordContent): Uint8Array {
  const json = utf8(JSON.stringify(content));
  const padded = new Uint8Array(Math.ceil(json.length / PADDING_BLOCK) * PADDING_BLOCK).fill(0x20);
  padded.set(json);
  const nonce = randomBytes(AEAD_NONCE);
  const sealed = aeadSeal(recordKey, nonce, padded, utf8(aadText(vaultId, recordId, keyEpoch)));
  const out = new Uint8Array(nonce.length + sealed.length);
  out.set(nonce);
  out.set(sealed, nonce.length);
  return new Uint8Array(buf(out));
}

/** Giải mã `nonce || bản mã || tag` rồi đọc JSON. Sai khóa, sai AAD hay bị sửa → lỗi `auth`. */
export function openSealedJson(key: Uint8Array, aadText: string, blob: Uint8Array): unknown {
  if (blob.length < AEAD_NONCE + AEAD_TAG) throw new VaultError('corrupt', 'bản ghi quá ngắn');
  const plain = aeadOpen(key, blob.subarray(0, AEAD_NONCE), blob.subarray(AEAD_NONCE), utf8(aadText));
  try {
    return JSON.parse(fromUtf8(plain));
  } catch {
    throw new VaultError('corrupt', 'bản ghi không đọc được');
  } finally {
    wipe(plain);
  }
}

/** Giải mã, xác thực và kiểm tra đúng id. Sai khóa, tráo dòng hay bị sửa → lỗi `auth`. */
export function openRecord(recordKey: Uint8Array, vaultId: string, recordId: string, keyEpoch: number, blob: Uint8Array): RecordContent {
  const c = openSealedJson(recordKey, aadText(vaultId, recordId, keyEpoch), blob) as RecordContent;
  const ok = recordId === META_ID ? typeof c?.meta === 'object' : (c?.item ?? c?.tombstone)?.id === recordId;
  if (!ok) throw new VaultError('corrupt', 'bản ghi không khớp id');
  return c;
}

/** Ghép các bản ghi thành dữ liệu kho đầy đủ. */
export function joinRecords(records: Map<string, RecordContent>): VaultPayload {
  const meta = records.get(META_ID)?.meta ?? {};
  const schema = typeof meta.schema === 'number' ? meta.schema : 1;
  if (schema > SUPPORTED_SCHEMA) throw new VaultError('unsupported', 'Kho dùng định dạng dữ liệu mới hơn. Hãy cập nhật.');
  const ids = [...records.keys()].filter((id) => id !== META_ID).sort();
  return {
    groups: [],
    ...meta,
    schema,
    items: ids.flatMap((id) => records.get(id)!.item ?? []),
    tombstones: ids.flatMap((id) => records.get(id)!.tombstone ?? []),
  };
}

/** Giải mã mọi bản ghi đã cất trên trình duyệt. Một bản ghi hỏng thì dừng, không bỏ qua. */
export async function openRecords(vaultKey: Uint8Array, vaultId: string, keyEpoch: number, records: Record<string, { blob: Uint8Array }>): Promise<VaultPayload> {
  const key = await deriveRecordKey(vaultKey);
  try {
    return joinRecords(new Map(Object.entries(records).map(([id, r]) => [id, openRecord(key, vaultId, id, keyEpoch, r.blob)])));
  } finally {
    wipe(key);
  }
}
