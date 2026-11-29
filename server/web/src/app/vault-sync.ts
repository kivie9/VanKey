// Tải kho từ máy chủ theo từng mục. Bản web chỉ ĐỌC: cất các bản ghi ở dạng còn mã hóa, lần sau chỉ tải phần đổi.
import { fromB64 } from '../core/bytes.ts';
import { getChanges, getVaultInfo } from './api.ts';
import type { StoredVault } from './db.ts';

const MAX_PAGES = 10_000;

export interface Pulled {
  vault: StoredVault;
  /** false: không có gì khác bản đang cất. */
  changed: boolean;
}

/** `null` nếu tài khoản chưa có kho trên máy chủ. */
export async function pullVault(token: string, local?: StoredVault): Promise<Pulled | null> {
  const info = await getVaultInfo(token);
  if (!info) return null;
  // Chỉ tải tiếp khi vẫn đúng kho, đúng đời khóa và số thứ tự không lùi (kho không bị tạo lại).
  const keep = local && local.vaultId === info.vaultId && local.keyEpoch === info.keyEpoch && info.seq >= local.since ? local : undefined;
  const records = { ...keep?.records };
  let since = keep?.since ?? 0;
  let changed = !keep || keep.headerVersion !== info.headerVersion;
  for (let page = 0; ; page++) {
    if (page >= MAX_PAGES) throw new Error('máy chủ trả về quá nhiều trang');
    const p = await getChanges(token, since);
    for (const r of p.records) {
      // Phiên bản lùi so với bản đã biết: máy chủ trả lại bản cũ, bỏ qua.
      if (r.rev < (records[r.id]?.rev ?? 0)) continue;
      if (r.rev !== records[r.id]?.rev) changed = true;
      records[r.id] = { rev: r.rev, blob: fromB64(r.blob) };
    }
    since = Math.max(since, p.next);
    if (!p.more) break;
  }
  return {
    vault: { format: 2, vaultId: info.vaultId, header: info.header, headerVersion: info.headerVersion, keyEpoch: info.keyEpoch, since, records, syncedAt: Date.now() },
    changed,
  };
}
