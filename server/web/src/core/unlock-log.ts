// Đọc lịch sử mở khóa trong dữ liệu kho (`vault-format.md` mục 6.1). Khớp `app/lib/core/vault/unlock_log.dart`.
// Bản web chỉ đọc: không ghi thêm dòng nào.
import type { VaultPayload } from './vault.ts';

export interface UnlockEvent {
  /** ISO 8601 UTC, đủ 6 chữ số phần lẻ. */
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

/** Các dòng đọc được (có thời điểm và thiết bị), mới nhất trước. Dòng hỏng thì bỏ qua. */
export function readUnlockLog(payload: VaultPayload): UnlockEvent[] {
  const raw = payload.unlockLog;
  if (!Array.isArray(raw)) return [];
  const out: UnlockEvent[] = [];
  for (const e of raw as (Record<string, unknown> | null)[]) {
    if (typeof e?.at !== 'string' || typeof e.device !== 'string') continue;
    out.push({ at: e.at, device: e.device, name: typeof e.name === 'string' ? e.name : '', method: typeof e.method === 'string' ? e.method : '', ok: e.ok !== false });
  }
  // `at` cùng định dạng nên so chuỗi là so thời gian.
  return out.sort((a, b) => (a.at < b.at ? 1 : a.at > b.at ? -1 : 0));
}
