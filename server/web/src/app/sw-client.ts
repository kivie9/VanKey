// Đăng ký service worker để app mở được khi không có mạng. Bản mới không thay ngay bản đang chạy: nó chờ tới khi
// người dùng bấm "Cập nhật" hoặc đóng hết các tab, nên trang đang dùng không bị tải lại giữa chừng.
// Đây không phải lớp bảo mật: sw.js tải từ máy chủ, bản độc hại có thể tự skipWaiting (threat-model.md, A14).
import { Timing } from './config.ts';

let waiting: ServiceWorker | null = null;
const readyListeners = new Set<() => void>();

function announce(w: ServiceWorker): void {
  waiting = w;
  for (const l of readyListeners) l();
}

export function onUpdateReady(fn: () => void): () => void {
  readyListeners.add(fn);
  if (waiting) fn();
  return () => readyListeners.delete(fn);
}

export function applyUpdate(): void {
  waiting?.postMessage('skip-waiting');
}

export function registerSw(): void {
  if (!('serviceWorker' in navigator)) return;
  const hadController = !!navigator.serviceWorker.controller;
  let reloading = false;
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    // Lần cài đầu tiên không cần tải lại; chỉ tải lại khi người dùng chọn cập nhật.
    if (!hadController || reloading) return;
    reloading = true;
    location.reload();
  });
  navigator.serviceWorker
    .register('/app/sw.js', { scope: '/app/', updateViaCache: 'none' })
    .then((reg) => {
      if (reg.waiting && navigator.serviceWorker.controller) announce(reg.waiting);
      reg.addEventListener('updatefound', () => {
        const w = reg.installing;
        w?.addEventListener('statechange', () => {
          if (w.state === 'installed' && navigator.serviceWorker.controller) announce(w);
        });
      });
      // Kiểm tra bản mới mỗi giờ khi trang còn mở.
      setInterval(() => void reg.update().catch(() => {}), Timing.updateCheck);
    })
    .catch(() => {
      // Không có service worker thì app vẫn chạy khi có mạng.
    });
}
