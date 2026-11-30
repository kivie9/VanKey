import { runBackup } from './backup.ts';
import type { R2Like } from './backup.ts';
import { D1Store } from './d1_store.ts';
import type { D1Like } from './d1_store.ts';
import { createHandler } from './handler.ts';
import { ErrorCode } from './errors.ts';

interface Env {
  DB: D1Like;
  /** Biến thường: số tài khoản tối đa (mặc định 200). */
  MAX_USERS?: string;
  /** Bí mật (`wrangler secret put TOKEN_SECRET`). */
  TOKEN_SECRET: string;
  /** Bí mật tùy chọn (`wrangler secret put REGISTER_CODE`, từ 12 ký tự): đã đặt thì tạo tài khoản phải nhập mã mời này. */
  REGISTER_CODE?: string;
  /** Bucket R2 nhận bản sao lưu hằng ngày (xem wrangler.toml). Không cấu hình thì không sao lưu. */
  BACKUPS?: R2Like;
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    if (!env.TOKEN_SECRET || env.TOKEN_SECRET.length < 32) {
      return new Response(JSON.stringify({ error: ErrorCode.misconfigured, message: 'TOKEN_SECRET chưa đặt hoặc quá ngắn (cần ≥ 32 ký tự)' }), {
        status: 500,
        headers: { 'content-type': 'application/json' },
      });
    }
    const handler = createHandler({
      store: new D1Store(env.DB),
      config: { tokenSecret: env.TOKEN_SECRET, registerCode: env.REGISTER_CODE, maxUsers: Number(env.MAX_USERS) || undefined },
    });
    return handler(req);
  },

  // Cron Trigger (wrangler.toml): sao lưu D1 vào R2. Lỗi được ném ra để hiện trong log của Cloudflare.
  async scheduled(controller: { scheduledTime: number }, env: Env): Promise<void> {
    if (!env.BACKUPS) {
      console.warn('chưa cấu hình bucket R2 BACKUPS: bỏ qua sao lưu');
      return;
    }
    const done = await runBackup(env.DB, env.BACKUPS, new Date(controller.scheduledTime));
    console.log('đã sao lưu', JSON.stringify(done));
  },
};
