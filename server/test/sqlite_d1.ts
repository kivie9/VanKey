// Giả lập phần D1 mà D1Store dùng, trên SQLite thật (node:sqlite) với đúng các file migration.
import { readdirSync, readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import type { D1Like } from '../src/d1_store.ts';

export function sqliteD1(): D1Like {
  const db = new DatabaseSync(':memory:');
  db.exec('PRAGMA foreign_keys = ON');
  const dir = new URL('../migrations/', import.meta.url);
  for (const f of readdirSync(dir).filter((n) => n.endsWith('.sql')).sort()) db.exec(readFileSync(new URL(f, dir), 'utf8'));
  return {
    prepare(sql: string) {
      const stmt = db.prepare(sql);
      let params: unknown[] = [];
      const api = {
        bind(...v: unknown[]) {
          params = v.map((x) => (x === undefined ? null : x));
          return api;
        },
        async first<T>() {
          return (stmt.get(...(params as any[])) as T) ?? null;
        },
        async all<T>() {
          return { results: stmt.all(...(params as any[])) as T[] };
        },
        async run() {
          return api.runSync();
        },
        runSync() {
          // D1 trả các dòng của câu SELECT cả khi chạy trong batch.
          if (/^\s*select/i.test(sql)) return { results: stmt.all(...(params as any[])) as unknown[], meta: { changes: 0 } };
          const r = stmt.run(...(params as any[]));
          return { meta: { changes: Number(r.changes) } };
        },
      };
      return api as any;
    },
    // D1 chạy cả loạt trong một giao dịch; ở đây chạy đồng bộ giữa BEGIN và COMMIT nên không ai chen vào được.
    async batch(statements: any[]) {
      db.exec('BEGIN');
      try {
        const out = statements.map((s) => s.runSync());
        db.exec('COMMIT');
        return out;
      } catch (e) {
        db.exec('ROLLBACK');
        throw e;
      }
    },
  };
}
