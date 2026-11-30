// Đọc lịch sử mở khóa (bảng riêng trên máy chủ, `docs/technical/sync.md`). Khớp `app/lib/core/vault/unlock_log.dart`.
// Bản web chỉ đọc: không ghi thêm dòng nào.
import { fromB64, utf8, wipe } from './bytes.ts';
import { hkdfSha256 } from './crypto.ts';
import { openSealedJson } from './records.ts';

export const UNLOCK_KEY_INFO = 'vankey/unlock/v1';

export interface UnlockEvent {
  id: string;
  /** ISO 8601 UTC. */
  at: string;
  device: string;
  name: string;
  method: string;
  ok: boolean;
}

const METHOD_LABELS: Record<string, string> = {
  password: 'Mật khẩu',
  recovery: 'Mã khôi phục',
  biometric: 'Sinh trắc học',
  remembered: 'Tự mở (không khóa)',
  signIn: 'Đăng nhập trên thiết bị',
  reauth: 'Xác thực lại',
};

export function unlockLabel(e: UnlockEvent): string {
  const method = Object.hasOwn(METHOD_LABELS, e.method) ? METHOD_LABELS[e.method] : e.method;
  return e.ok ? method : `Nhập sai: ${method}`;
}

/**
 * Giải mã các dòng tải từ máy chủ, mới nhất trước. Dòng không giải mã được (bị sửa, tráo id, khóa cũ) hoặc thiếu
 * thời điểm, thiết bị thì bỏ qua. Số phần lẻ của giây trong `at` không cố định, nên so theo thời điểm.
 */
export async function openUnlockEvents(vaultKey: Uint8Array, vaultId: string, rows: { id: string; blob: string }[]): Promise<UnlockEvent[]> {
  const key = await hkdfSha256(vaultKey, new Uint8Array(0), utf8(UNLOCK_KEY_INFO));
  const out: UnlockEvent[] = [];
  try {
    for (const row of rows) {
      let e: Record<string, unknown> | null;
      try {
        e = openSealedJson(key, `${UNLOCK_KEY_INFO}|${vaultId}|${row.id}|0`, fromB64(row.blob)) as Record<string, unknown> | null;
      } catch {
        continue;
      }
      if (typeof e?.at !== 'string' || Number.isNaN(Date.parse(e.at)) || typeof e.device !== 'string') continue;
      out.push({ id: row.id, at: e.at, device: e.device, name: typeof e.name === 'string' ? e.name : '', method: typeof e.method === 'string' ? e.method : '', ok: e.ok !== false });
    }
  } finally {
    wipe(key);
  }
  return out.sort((a, b) => Date.parse(b.at) - Date.parse(a.at));
}
