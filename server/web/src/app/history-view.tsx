// Lịch sử đăng nhập (danh sách phiên do máy chủ giữ) và lịch sử mở khóa (nằm trong kho, giải mã trên trình duyệt).
// Chỉ để xem: gỡ thiết bị làm trên app.
import { useEffect, useMemo, useState } from 'preact/hooks';
import { readUnlockLog, unlockLabel } from '../core/unlock-log.ts';
import type { VaultPayload } from '../core/vault.ts';
import * as c from './controller.ts';
import { Icon } from './icons.tsx';

/** Khớp `REFRESH_TTL` của máy chủ: phiên hết hạn sau chừng này giây tính từ lúc đăng nhập. */
const SESSION_TTL = 90 * 24 * 3600;

const time = (d: Date) => (Number.isNaN(d.getTime()) ? '' : d.toLocaleString('vi-VN', { dateStyle: 'medium', timeStyle: 'medium' }));

export function LoginHistory({ online }: { online: boolean }) {
  const [result, setResult] = useState<c.DevicesResult | null>(null);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    setResult(null);
    void c.loadDevices().then((r) => live && setResult(r));
    return () => {
      live = false;
    };
  }, [online, attempt]);

  // Mới đăng nhập nhất trước.
  const list = result?.ok ? [...result.devices].sort((a, b) => b.createdAt - a.createdAt) : [];
  const now = Date.now() / 1000;

  return (
    <div class="history">
      <h2>Lịch sử đăng nhập</h2>
      <p class="muted small">
        Các phiên đăng nhập tài khoản mà máy chủ còn giữ. Phiên đã đăng xuất hoặc bị gỡ không còn trong danh sách, và các lần đăng nhập sai không được liệt kê. Thấy thiết bị lạ thì gỡ trên app (Cài đặt, mục Đồng bộ, Thiết bị đã đăng nhập) rồi đổi mật khẩu.
      </p>
      {!result ? (
        <p class="muted" role="status">
          Đang tải…
        </p>
      ) : !result.ok ? (
        <div role="alert">
          <p>{result.message}</p>
          <button type="button" class="btn small" onClick={() => setAttempt(attempt + 1)}>
            Thử lại
          </button>
        </div>
      ) : (
        <ul class="hlist">
          {list.map((d) => (
            <li key={d.id} class="hrow">
              <span class="hicon">
                <Icon name="devices" size={19} />
              </span>
              <span class="htext">
                <span class="htitle">
                  {d.name}
                  {d.current && <span class="hbadge">Trình duyệt này</span>}
                  {d.createdAt + SESSION_TTL <= now && <span class="hbadge dim">Đã hết hạn</span>}
                </span>
                <span class="hsub">Đăng nhập: {time(new Date(d.createdAt * 1000))}</span>
                <span class="hsub">Hoạt động lần cuối: {time(new Date(d.lastSeen * 1000))}</span>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

export function UnlockHistory({ payload }: { payload: VaultPayload }) {
  const events = useMemo(() => readUnlockLog(payload), [payload]);
  return (
    <div class="history">
      <h2>Lịch sử mở khóa</h2>
      <p class="muted small">
        Do app ghi, được mã hóa và đồng bộ cùng kho, giữ 50 dòng gần nhất cho mỗi thiết bị. Mở khóa trên bản web không được ghi. Người mở được kho hoặc can thiệp vào máy có thể làm sai lịch sử.
      </p>
      {events.length === 0 ? (
        <p>Chưa có lần mở khóa nào được ghi.</p>
      ) : (
        <ul class="hlist">
          {events.map((e, i) => (
            <li key={i} class={`hrow${e.ok ? '' : ' bad'}`}>
              <span class="hicon">
                <Icon name={e.ok ? 'unlock' : 'alert'} size={19} />
              </span>
              <span class="htext">
                <span class="htitle">{unlockLabel(e)}</span>
                <span class="hsub">{[time(new Date(e.at)), e.name].filter(Boolean).join(' · ')}</span>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
