// Hằng số của bản web khớp máy chủ, và không viết thẳng giá trị đã có chỗ chung (src/app/config.ts, format.ts).
//   node --test web/test/config.test.ts
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import { MAX_UNLOCK_EVENTS, REFRESH_TTL } from '../../src/handler.ts';
import { ServerLimits } from '../src/app/config.ts';

test('giới hạn phía máy chủ mà bản web chép lại vẫn khớp handler.ts', () => {
  assert.equal(ServerLimits.sessionTtlSeconds, REFRESH_TTL);
  assert.equal(ServerLimits.maxUnlockEvents, MAX_UNLOCK_EVENTS);
});

const srcDir = new URL('../src/', import.meta.url);
const files = (readdirSync(srcDir, { recursive: true }) as string[])
  .map((f) => f.replaceAll('\\', '/'))
  .filter((f) => /\.tsx?$/.test(f) && !f.endsWith('.gen.ts'))
  .map((f) => ({ path: f, lines: readFileSync(new URL(f, srcDir), 'utf8').split('\n') }));

function offenders(re: RegExp, allow: string[] = []): string[] {
  const out: string[] = [];
  for (const f of files) {
    if (allow.some((a) => f.path.endsWith(a))) continue;
    f.lines.forEach((line, i) => {
      if (re.test(line) && !line.trimStart().startsWith('//')) out.push(`${f.path}:${i + 1}  ${line.trim()}`);
    });
  }
  return out;
}

test('đọc được mã nguồn', () => assert.ok(files.length > 20));

test('thời gian chờ nằm trong Timing (config.ts)', () => {
  // Số mili giây viết thẳng vào setTimeout/setInterval hoặc so với Date.now().
  const re = /set(Timeout|Interval)\([^,]+,\s*[\d_]+\s*\)|Date\.now\(\)[^;]*[<>]=?\s*[\d_]{4,}|\d+_?000\b.*(ms|MS|giây)|[0-9]+ \* (60_000|3600)/;
  assert.deepEqual(offenders(re, ['app/config.ts', 'app/format.ts']), []);
});

test('ngày giờ định dạng qua format.ts', () => {
  assert.deepEqual(offenders(/toLocale(Date|Time)?String|'vi-VN'/, ['app/format.ts', 'app/config.ts']), []);
});

test('khóa lưu trữ trên trình duyệt dùng StorageKeys', () => {
  const re = /(localStorage|sessionStorage)\.\w+\(\s*[`'"]|db\.(get|put|del)(<\w+>)?\(\s*[`'"]|indexedDB\.open\(\s*'|locks\.request\(\s*'/;
  assert.deepEqual(offenders(re, ['app/config.ts']), []);
});
