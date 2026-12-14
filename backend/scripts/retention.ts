/**
 * Weekly retention cohorts for bet X1 (ADR 0096):
 *   cd backend && node scripts/retention.ts
 * One read-only query on production D1 through wrangler (the last 90 days); prints a Markdown table, counts only.
 * `day_active` is sent only by builds after 2026-12-14: installs opened before the first one received show « - ».
 */

import { execFileSync } from 'node:child_process';
import { DAY_MS, type InstallEventRow, cohorts, retentionMarkdown } from './retention-report.ts';

const now = Date.now();
const sql = `SELECT json_extract(detail,'$.installId') installId, name, at_ms at FROM events
WHERE at_ms >= ${now - 90 * DAY_MS} AND name IN ('first_open','first_play','day_active') AND detail LIKE '%installId%'`;

const output = execFileSync('npx', ['wrangler', 'd1', 'execute', 'plaid-db', '--remote', '--json', '--command', sql], {
  encoding: 'utf8', maxBuffer: 64 << 20,
});
const rows: InstallEventRow[] = JSON.parse(output)[0].results;
console.log(retentionMarkdown(cohorts(rows, now)));
