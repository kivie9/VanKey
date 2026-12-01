// Tạo mật khẩu ngẫu nhiên, cùng bộ ký tự và quy tắc với `app/lib/core/security/password_generator.dart`.
// Nguồn ngẫu nhiên là `crypto.getRandomValues`, lấy chỉ số không thiên lệch modulo.

export interface PasswordOptions {
  length: number;
  upper: boolean;
  lower: boolean;
  digits: boolean;
  symbols: boolean;
  /** Bỏ các ký tự dễ nhầm (I O l 0 1). */
  avoidAmbiguous: boolean;
}

export const DEFAULT_PASSWORD_OPTIONS: PasswordOptions = {
  length: 20,
  upper: true,
  lower: true,
  digits: true,
  symbols: true,
  avoidAmbiguous: true,
};

export const PASSWORD_LENGTH = { min: 8, max: 64 } as const;

// [bỏ ký tự dễ nhầm, đầy đủ]
const SETS = {
  upper: ['ABCDEFGHJKLMNPQRSTUVWXYZ', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'],
  lower: ['abcdefghijkmnopqrstuvwxyz', 'abcdefghijklmnopqrstuvwxyz'],
  digits: ['23456789', '0123456789'],
  symbols: ['!@#$%^&*-_=+?', '!@#$%^&*()-_=+[]{};:,.<>?/'],
} as const;

function classesOf(o: PasswordOptions): string[] {
  return (Object.keys(SETS) as (keyof typeof SETS)[]).filter((k) => o[k]).map((k) => SETS[k][o.avoidAmbiguous ? 0 : 1]);
}

/** Số nguyên đều trong [0, n): bỏ phần dư ở cuối dải 32 bit. */
function randomInt(n: number): number {
  const limit = 2 ** 32 - (2 ** 32 % n);
  const a = new Uint32Array(1);
  do crypto.getRandomValues(a);
  while (a[0] >= limit);
  return a[0] % n;
}

/** Mật khẩu có ít nhất một ký tự của mỗi loại được bật. */
export function generatePassword(o: PasswordOptions): string {
  const classes = classesOf(o);
  if (!classes.length) throw new Error('phải bật ít nhất một loại ký tự');
  if (!Number.isInteger(o.length) || o.length < PASSWORD_LENGTH.min || o.length > PASSWORD_LENGTH.max) throw new Error('độ dài không hợp lệ');
  const all = classes.join('');
  const pick = (s: string) => s[randomInt(s.length)];
  const chars = classes.map(pick);
  while (chars.length < o.length) chars.push(pick(all));
  // Xáo trộn Fisher-Yates để ký tự đảm bảo không luôn nằm ở đầu.
  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

export type StrengthLevel = 'weak' | 'fair' | 'strong' | 'veryStrong';

/** Độ mạnh của mật khẩu **sinh ngẫu nhiên** theo entropy; cùng các ngưỡng với app. Không dùng cho mật khẩu tự đặt. */
export function randomStrength(o: PasswordOptions): { bits: number; level: StrengthLevel } {
  const pool = classesOf(o).join('').length;
  const bits = pool ? o.length * Math.log2(pool) : 0;
  return { bits, level: bits < 40 ? 'weak' : bits < 60 ? 'fair' : bits < 80 ? 'strong' : 'veryStrong' };
}
