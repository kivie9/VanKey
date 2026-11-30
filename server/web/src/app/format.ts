// Định dạng ngày giờ hiển thị: mọi màn dùng chung, không tự gọi toLocaleString riêng.
import { LOCALE } from './config.ts';

type Input = Date | number | string | undefined | null;

function toDate(v: Input): Date | null {
  if (v === undefined || v === null || v === '') return null;
  const d = v instanceof Date ? v : new Date(v);
  return Number.isNaN(d.getTime()) ? null : d;
}

/** Ngày giờ đầy đủ (tới giây). Giá trị rỗng hoặc hỏng thì trả chuỗi rỗng. */
export const formatDateTime = (v: Input): string =>
  toDate(v)?.toLocaleString(LOCALE, { dateStyle: 'medium', timeStyle: 'medium' }) ?? '';

/** Ngày giờ rút gọn (tới phút). */
export const formatDateTimeShort = (v: Input): string =>
  toDate(v)?.toLocaleString(LOCALE, { dateStyle: 'medium', timeStyle: 'short' }) ?? '';

/** Mốc thời gian máy chủ gửi (giây Unix) sang Date. */
export const fromUnixSeconds = (s: number): Date => new Date(s * 1000);

/** Số phút đã trôi qua kể từ [ms] (làm tròn). */
export const minutesSince = (ms: number, now = Date.now()): number => Math.round((now - ms) / 60_000);
