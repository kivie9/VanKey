// Đổi một file sao lưu (tải từ R2) thành file SQL để khôi phục vào database TRỐNG đã chạy đủ migration.
//
//   node dev/restore-backup.ts <backup.json> <restore.sql>
//
// Cách khôi phục đầy đủ: docs/operations/operations-notes.md.
import { readFileSync, writeFileSync } from 'node:fs';
import { restoreStatements } from '../src/backup.ts';
import type { Backup } from '../src/backup.ts';

const [input, output] = process.argv.slice(2);
if (!input || !output) {
  console.error('Cách dùng: node dev/restore-backup.ts <backup.json> <restore.sql>');
  process.exit(1);
}
const backup = JSON.parse(readFileSync(input, 'utf8')) as Backup;
const statements = restoreStatements(backup);
// `wx`: không ghi đè file đã có.
writeFileSync(output, statements.join('\n') + '\n', { flag: 'wx' });
const rows = Object.entries(backup.tables).map(([t, r]) => `${t}: ${r.length}`);
console.log(`Bản sao lưu lúc ${backup.createdAt}. ${rows.join(', ')}. Đã ghi ${statements.length} câu lệnh vào ${output}.`);
