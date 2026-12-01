// Phần hiện mã 2FA dùng chung: đồng hồ, tính mã, vòng đếm ngược.
import { useEffect, useState } from 'preact/hooks';
import { otpCode } from '../core/otp.ts';
import type { OtpState } from '../core/otp.ts';
import type { TotpJson } from '../core/vault.ts';

// Một đồng hồ dùng chung, chỉ chạy khi có nơi cần. Chỉ nơi đang hiện mã mới vẽ lại mỗi giây,
// không vẽ lại cả màn kho.
const clockListeners = new Set<(now: number) => void>();
let clockTimer = 0;

export function useNow(active: boolean): number {
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    if (!active) return;
    setNow(Date.now());
    clockListeners.add(setNow);
    clockTimer ||= window.setInterval(() => {
      const t = Date.now();
      for (const listener of clockListeners) listener(t);
    }, 1000);
    return () => {
      clockListeners.delete(setNow);
      if (clockListeners.size === 0) {
        clearInterval(clockTimer);
        clockTimer = 0;
      }
    };
  }, [active]);
  return now;
}

export function useOtp(t: TotpJson | null | undefined, now: number): OtpState | null {
  const [s, setS] = useState<OtpState | null>(null);
  const period = t?.period || 30;
  const slot = t ? (t.kind === 'hotp' ? 0 : Math.floor(now / 1000 / period)) : -1;
  useEffect(() => {
    if (!t) return setS(null);
    let live = true;
    otpCode(t, now)
      .then((r) => live && setS(r))
      .catch(() => live && setS(null));
    return () => {
      live = false;
    };
  }, [t, slot]);
  if (!s || !t || t.kind === 'hotp') return s;
  return { ...s, remaining: period - (Math.floor(now / 1000) % period) };
}

export function Ring({ remaining, period, size = 18 }: { remaining: number; period: number; size?: number }) {
  const r = size / 2 - 2;
  const len = 2 * Math.PI * r;
  return (
    <svg class={`ring${remaining <= 5 ? ' low' : ''}`} width={size} height={size} viewBox={`0 0 ${size} ${size}`} aria-label={`còn ${remaining} giây`} role="img">
      <circle cx={size / 2} cy={size / 2} r={r} class="ring-bg" />
      <circle cx={size / 2} cy={size / 2} r={r} class="ring-fg" stroke-dasharray={len} stroke-dashoffset={len * (1 - remaining / period)} />
    </svg>
  );
}

export const formatCode = (code: string) => (code.length === 6 ? `${code.slice(0, 3)} ${code.slice(3)}` : code.length === 8 ? `${code.slice(0, 4)} ${code.slice(4)}` : code);
