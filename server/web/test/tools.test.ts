// Công cụ trên web: tạo mật khẩu và đọc khóa 2FA dán vào.
//   node --test web/test/tools.test.ts
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { otpCode, parseOtpInput } from '../src/core/otp.ts';
import { DEFAULT_PASSWORD_OPTIONS, PASSWORD_LENGTH, generatePassword, randomStrength } from '../src/core/password.ts';

// RFC 6238: khóa "12345678901234567890".
const RFC = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

test('mật khẩu đúng độ dài, đủ mỗi loại đã bật, không có ký tự dễ nhầm', () => {
  for (let i = 0; i < 200; i++) {
    const pw = generatePassword({ ...DEFAULT_PASSWORD_OPTIONS, length: PASSWORD_LENGTH.min });
    assert.equal(pw.length, PASSWORD_LENGTH.min);
    for (const re of [/[A-Z]/, /[a-z]/, /[0-9]/, /[^A-Za-z0-9]/]) assert.match(pw, re);
    assert.doesNotMatch(pw, /[IOl01]/);
  }
});

test('chỉ bật số thì chỉ có số; không bật gì hoặc độ dài sai thì báo lỗi', () => {
  const only = { ...DEFAULT_PASSWORD_OPTIONS, upper: false, lower: false, symbols: false, avoidAmbiguous: false };
  assert.match(generatePassword({ ...only, length: 64 }), /^[0-9]{64}$/);
  assert.throws(() => generatePassword({ ...only, digits: false }));
  assert.throws(() => generatePassword({ ...only, length: PASSWORD_LENGTH.min - 1 }));
  assert.throws(() => generatePassword({ ...only, length: PASSWORD_LENGTH.max + 1 }));
  assert.equal(randomStrength({ ...only, length: 8 }).level, 'weak');
  assert.equal(randomStrength(DEFAULT_PASSWORD_OPTIONS).level, 'veryStrong');
});

test('khóa trần có khoảng trắng, chữ thường', async () => {
  const { totp, label } = parseOtpInput(` ${RFC.toLowerCase().replace(/(.{4})/g, '$1 ')} `);
  assert.equal(totp.secret, RFC);
  assert.equal(label, '');
  assert.equal((await otpCode({ ...totp, digits: 8 }, 59_000)).code, '94287082');
});

test('link otpauth: nhãn, tham số, hotp, steam', async () => {
  const a = parseOtpInput(`otpauth://totp/ACME%20Co:an%40vd.com?secret=${RFC}&digits=8&period=30`);
  assert.equal(a.label, 'ACME Co (an@vd.com)');
  assert.equal((await otpCode(a.totp, 59_000)).code, '94287082');
  // RFC 4226, bộ đếm 1.
  const h = parseOtpInput(`otpauth://hotp/an?secret=${RFC}&counter=1&issuer=X`);
  assert.equal(h.label, 'X (an)');
  assert.equal((await otpCode(h.totp, 0)).code, '287082');
  assert.equal(parseOtpInput(`otpauth://totp/Steam:an?secret=${RFC}&encoder=steam`).totp.kind, 'steam');
});

test('đầu vào hỏng thì báo lỗi', () => {
  for (const bad of [
    'abc',
    'khong-phai-khoa-189',
    'otpauth://totp/a',
    `otpauth://motp/a?secret=${RFC}`,
    `otpauth://hotp/a?secret=${RFC}`,
    `otpauth://totp/a?secret=${RFC}&digits=9`,
    `otpauth://totp/a?secret=${RFC}&period=0`,
    `otpauth://totp/a?secret=${RFC}&algorithm=MD5`,
    `otpauth://totp/a?secret=${RFC}&algorithm=toString`,
  ])
    assert.throws(() => parseOtpInput(bad), bad);
});
