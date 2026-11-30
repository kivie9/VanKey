// Lịch sử đăng nhập (danh sách phiên do máy chủ giữ) và lịch sử mở khóa (do app gửi lên, giải mã trên trình duyệt).
// Chỉ để xem: gỡ thiết bị làm trên app.
import { useEffect, useState } from 'preact/hooks';
import { unlockLabel } from '../core/unlock-log.ts';
import * as c from './controller.ts';
import { Icon } from './icons.tsx';
import { ServerLimits } from './config.ts';
import { formatDateTime, fromUnixSeconds } from './format.ts';


/** Tải khi mở màn và khi có mạng trở lại. `result` là `null` trong lúc tải. */
function useLoaded<T>(read: () => Promise<c.Loaded<T>>, online: boolean) {
  const [result, setResult] = useState<c.Loaded<T> | null>(null);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    setResult(null);
    void read().then((r) => live && setResult(r));
    return () => {
      live = false;
    };
  }, [online, attempt]);
  return { result, retry: () => setAttempt(attempt + 1) };
}

function Pending<T>({ result, retry }: { result: c.Loaded<T> | null; retry: () => void }) {
  if (!result) {
    return (
      <p class="muted" role="status">
        Đang tải…
      </p>
    );
  }
  if (result.ok) return null;
  return (
    <div role="alert">
      <p>{result.message}</p>
      <button type="button" class="btn small" onClick={retry}>
        Thử lại
      </button>
    </div>
  );
}

export function LoginHistory({ online }: { online: boolean }) {
  const { result, retry } = useLoaded(c.loadDevices, online);

  // Mới đăng nhập nhất trước.
  const list = result?.ok ? [...result.value].sort((a, b) => b.createdAt - a.createdAt) : [];
  const now = Date.now() / 1000;

  return (
    <div class="history">
      <h2>Lịch sử đăng nhập</h2>
      <p class="muted small">
        Các phiên đăng nhập tài khoản mà máy chủ còn giữ. Phiên đã đăng xuất hoặc bị gỡ không còn trong danh sách, và các lần đăng nhập sai không được liệt kê. Thấy thiết bị lạ thì gỡ trên app (Cài đặt, mục Đồng bộ, Thiết bị đã đăng nhập) rồi đổi mật khẩu.
      </p>
      {!result?.ok ? (
        <Pending result={result} retry={retry} />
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
                  {d.createdAt + ServerLimits.sessionTtlSeconds <= now && <span class="hbadge dim">Đã hết hạn</span>}
                </span>
                <span class="hsub">Đăng nhập: {formatDateTime(fromUnixSeconds(d.createdAt))}</span>
                <span class="hsub">Hoạt động lần cuối: {formatDateTime(fromUnixSeconds(d.lastSeen))}</span>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

export function UnlockHistory({ online }: { online: boolean }) {
  const { result, retry } = useLoaded(c.loadUnlockHistory, online);
  return (
    <div class="history">
      <h2>Lịch sử mở khóa</h2>
      <p class="muted small">
        Do app gửi lên, được mã hóa và lưu tách khỏi kho, máy chủ giữ {ServerLimits.maxUnlockEvents} dòng gần nhất. Mở khóa trên bản web không được ghi. Người mở được kho hoặc can thiệp vào máy có thể làm sai lịch sử.
      </p>
      {!result?.ok ? (
        <Pending result={result} retry={retry} />
      ) : result.value.length === 0 ? (
        <p>Chưa có lần mở khóa nào được ghi.</p>
      ) : (
        <ul class="hlist">
          {result.value.map((e) => (
            <li key={e.id} class={`hrow${e.ok ? '' : ' bad'}`}>
              <span class="hicon">
                <Icon name={e.ok ? 'unlock' : 'alert'} size={19} />
              </span>
              <span class="htext">
                <span class="htitle">{unlockLabel(e)}</span>
                <span class="hsub">{[formatDateTime(e.at), e.name].filter(Boolean).join(' · ')}</span>
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
