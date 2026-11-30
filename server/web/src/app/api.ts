// Gọi API của chính Worker này (cùng origin, nên không cần CORS). Khớp `server/src/handler.ts`.
import { Timing } from './config.ts';
import { ErrorCode } from '../../../src/errors.ts';

export class ApiError extends Error {
  readonly status: number;
  readonly code: string;
  readonly retryAfter?: number;
  constructor(status: number, code: string, message: string, retryAfter?: number) {
    super(message);
    this.status = status;
    this.code = code;
    this.retryAfter = retryAfter;
  }
}

export class NetworkError extends Error {}

export interface Session {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  deviceId: string;
  accountId: string;
  username: string;
}

async function call(path: string, init: RequestInit): Promise<Response> {
  // AbortController + setTimeout thay cho AbortSignal.timeout (Safari dưới 16 không có).
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), Timing.apiTimeout);
  try {
    return await fetch(path, { ...init, cache: 'no-store', credentials: 'omit', signal: ctrl.signal });
  } catch (e) {
    const reason = ctrl.signal.aborted ? 'hết thời gian chờ' : e instanceof Error ? `${e.name}: ${e.message}` : String(e);
    throw new NetworkError(reason);
  } finally {
    clearTimeout(timer);
  }
}

async function toError(res: Response): Promise<ApiError> {
  try {
    const j = await res.json();
    return new ApiError(res.status, String(j.error ?? 'error'), String(j.message ?? `Máy chủ trả về lỗi ${res.status}`), j.retryAfter);
  } catch {
    return new ApiError(res.status, 'error', `Máy chủ trả về lỗi ${res.status}`);
  }
}

async function postJson<T>(path: string, body: unknown, token?: string): Promise<T> {
  const headers: Record<string, string> = { 'content-type': 'application/json' };
  if (token) headers.authorization = `Bearer ${token}`;
  const res = await call(path, { method: 'POST', headers, body: JSON.stringify(body) });
  if (!res.ok) throw await toError(res);
  return (res.status === 204 ? undefined : await res.json()) as T;
}

export const login = (username: string, authKey: string, deviceName: string) =>
  postJson<Session>('/auth/login', { username, authKey, deviceName });

export const refresh = (refreshToken: string) => postJson<Session>('/auth/refresh', { refreshToken });

export const logout = (accessToken: string) => postJson<void>('/auth/logout', {}, accessToken);

export interface VaultInfo {
  vaultId: string;
  header: unknown;
  headerVersion: number;
  keyEpoch: number;
  seq: number;
}
export interface ChangesPage {
  records: { id: string; rev: number; seq: number; blob: string }[];
  next: number;
  more: boolean;
}

async function get(path: string, accessToken: string): Promise<Response> {
  return call(path, { method: 'GET', headers: { authorization: `Bearer ${accessToken}` } });
}

/** `null` nếu tài khoản chưa có kho. */
export async function getVaultInfo(accessToken: string): Promise<VaultInfo | null> {
  const res = await get('/v2/vault', accessToken);
  if (res.ok) return (await res.json()) as VaultInfo;
  const error = await toError(res);
  if (res.status === 404 && error.code === ErrorCode.noVault) return null;
  throw error;
}

export async function getChanges(accessToken: string, since: number): Promise<ChangesPage> {
  const res = await get(`/v2/changes?since=${since}`, accessToken);
  if (!res.ok) throw await toError(res);
  return (await res.json()) as ChangesPage;
}

export interface DeviceInfo {
  id: string;
  name: string;
  /** Giây UNIX lúc đăng nhập. */
  createdAt: number;
  lastSeen: number;
  current: boolean;
}

export async function getDevices(accessToken: string): Promise<DeviceInfo[]> {
  const res = await get('/devices', accessToken);
  if (!res.ok) throw await toError(res);
  return ((await res.json()) as { devices: DeviceInfo[] }).devices;
}

/** Lịch sử mở khóa, còn mã hóa. */
export async function getUnlockEvents(accessToken: string): Promise<{ id: string; blob: string }[]> {
  const res = await get('/v2/unlock-events', accessToken);
  if (!res.ok) throw await toError(res);
  return ((await res.json()) as { events: { id: string; blob: string }[] }).events;
}

/** Tên thiết bị hiện trong danh sách thiết bị của tài khoản. */
export function deviceName(): string {
  const ua = navigator.userAgent;
  const browser = /Edg\//.test(ua) ? 'Edge' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Trình duyệt';
  const os = /Android/.test(ua) ? 'Android' : /iPhone|iPad/.test(ua) ? 'iOS' : /Windows/.test(ua) ? 'Windows' : /Mac OS/.test(ua) ? 'macOS' : /Linux/.test(ua) ? 'Linux' : '';
  return `Web · ${browser}${os ? ` · ${os}` : ''}`;
}
