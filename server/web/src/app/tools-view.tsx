// Công cụ chạy hoàn toàn trong trình duyệt: tạo mật khẩu và lấy mã 2FA nhanh.
// Không ghi vào kho, không gửi lên máy chủ. Rời trang này hoặc khóa là mất.
import { useMemo, useState } from 'preact/hooks';
import { parseOtpInput } from '../core/otp.ts';
import type { OtpInput } from '../core/otp.ts';
import { DEFAULT_PASSWORD_OPTIONS, PASSWORD_LENGTH, generatePassword, randomStrength } from '../core/password.ts';
import type { PasswordOptions, StrengthLevel } from '../core/password.ts';
import { Icon } from './icons.tsx';
import { Ring, formatCode, useNow, useOtp } from './otp-ui.tsx';

/** Chép vào bộ nhớ tạm (tự xóa sau một lúc) và báo `done`. */
type Copy = (text: string, done: string) => void;

const STRENGTH_LABELS: Record<StrengthLevel, string> = { weak: 'Yếu', fair: 'Tạm được', strong: 'Mạnh', veryStrong: 'Rất mạnh' };

const TOGGLES: [Exclude<keyof PasswordOptions, 'length'>, string][] = [
  ['upper', 'Chữ HOA'],
  ['lower', 'Chữ thường'],
  ['digits', 'Số'],
  ['symbols', 'Ký hiệu'],
  ['avoidAmbiguous', 'Bỏ ký tự dễ nhầm (I, O, l, 0, 1)'],
];

const charClass = (ch: string) => (/[0-9]/.test(ch) ? 'ch-digit' : /[A-Za-z]/.test(ch) ? undefined : 'ch-symbol');

export function GeneratorTool({ onCopy }: { onCopy: Copy }) {
  const [state, setState] = useState(() => ({ options: DEFAULT_PASSWORD_OPTIONS, password: generatePassword(DEFAULT_PASSWORD_OPTIONS) }));
  const { options, password } = state;
  const strength = randomStrength(options);
  const apply = (next: PasswordOptions) => {
    // Phải còn ít nhất một loại ký tự.
    if (!next.upper && !next.lower && !next.digits && !next.symbols) next = { ...next, lower: true };
    setState({ options: next, password: generatePassword(next) });
  };
  return (
    <div class="tool">
      <h2>Tạo mật khẩu</h2>
      <p class="muted small">Tạo ngay trong trình duyệt, không lưu lại. Muốn giữ thì chép rồi thêm vào kho trên app.</p>
      <div class="tool-box">
        <output class="pw-output mono" aria-label="Mật khẩu vừa tạo">
          {[...password].map((ch, i) => (
            <span key={i} class={charClass(ch)}>
              {ch}
            </span>
          ))}
        </output>
        <div class={`strength ${strength.level}`}>
          <meter min={0} max={100} value={Math.min(100, strength.bits)} aria-label="Độ mạnh" />
          <span>
            {STRENGTH_LABELS[strength.level]} · {Math.round(strength.bits)} bit
          </span>
        </div>
        <div class="tool-actions">
          <button type="button" class="btn primary" onClick={() => onCopy(password, 'Đã chép mật khẩu')}>
            <Icon name="copy" size={18} />
            Chép
          </button>
          <button type="button" class="btn" onClick={() => apply(options)}>
            <Icon name="sync" size={18} />
            Tạo lại
          </button>
        </div>
      </div>
      <div class="tool-box">
        <label class="pw-length">
          <span>Độ dài: {options.length}</span>
          <input type="range" min={PASSWORD_LENGTH.min} max={PASSWORD_LENGTH.max} value={options.length} onInput={(e) => apply({ ...options, length: Number(e.currentTarget.value) })} />
        </label>
        {TOGGLES.map(([k, label]) => (
          <label key={k} class="pw-toggle">
            <span>{label}</span>
            <input type="checkbox" checked={options[k]} onClick={(e) => apply({ ...options, [k]: e.currentTarget.checked })} />
          </label>
        ))}
      </div>
    </div>
  );
}

export function QuickOtpTool({ onCopy }: { onCopy: Copy }) {
  const [input, setInput] = useState('');
  const parsed = useMemo((): { value: OtpInput | null; error: string } => {
    if (!input.trim()) return { value: null, error: '' };
    try {
      return { value: parseOtpInput(input), error: '' };
    } catch (e) {
      return { value: null, error: (e as Error).message };
    }
  }, [input]);
  const totp = parsed.value?.totp ?? null;
  const now = useNow(!!totp);
  const otp = useOtp(totp, now);
  return (
    <div class="tool">
      <h2>Mã 2FA nhanh</h2>
      <p class="muted small">Dán khóa bí mật hoặc link otpauth:// để lấy mã ngay. Khóa chỉ nằm trong trang này, không lưu và không gửi đi đâu.</p>
      <label class="field">
        Khóa 2FA
        <input
          type="text"
          class="mono"
          value={input}
          onInput={(e) => setInput(e.currentTarget.value)}
          placeholder="JBSW Y3DP EHPK 3PXP hoặc otpauth://…"
          autocomplete="off"
          autocapitalize="off"
          autocorrect="off"
          spellcheck={false}
          aria-invalid={!!parsed.error}
        />
      </label>
      {parsed.error && (
        <p class="tool-error small" role="alert">
          Không đọc được: {parsed.error}.
        </p>
      )}
      {totp && otp && (
        <div class="otp-box">
          <div>
            <div class="flabel">{parsed.value!.label || 'Mã 2FA'}</div>
            <div class="otp-big mono">{formatCode(otp.code)}</div>
            {totp.kind === 'hotp' && <div class="muted small">Mã theo bộ đếm (HOTP), số {totp.counter}.</div>}
          </div>
          {otp.remaining != null && <Ring remaining={otp.remaining} period={otp.period} size={30} />}
          <button type="button" class="icon-btn2" onClick={() => onCopy(otp.code, 'Đã chép mã 2FA')} aria-label="Chép mã 2FA" title="Chép mã 2FA">
            <Icon name="copy" size={19} />
          </button>
        </div>
      )}
      {input && (
        <button type="button" class="btn small" onClick={() => setInput('')}>
          Xóa khóa
        </button>
      )}
    </div>
  );
}
