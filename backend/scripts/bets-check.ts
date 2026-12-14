/**
 * Says whether audit bets N1 and N2 pass, so whether the N4 feature freeze can end (ADR 0095):
 *   cd backend && node scripts/bets-check.ts
 * One read-only query on production D1 through wrangler; prints a Markdown table, counts only.
 */

import { execFileSync } from 'node:child_process';
import { type InstallEvent, betsMarkdown, checkBets, windowStart } from './bets-check-report.ts';

const now = Date.now();
// Recoveries (`up:ok…`, ADR 0091) are reported as home_failed but are not a degraded home.
const sql = `SELECT json_extract(detail,'$.installId') installId, json_extract(detail,'$.platform') platform, name,
  min(at_ms) firstAt, max(account_id IS NOT NULL) signed
FROM events
WHERE at_ms >= ${windowStart(now).from} AND detail LIKE '%installId%'
  AND name IN ('first_open','first_play','home_failed','paywall_view','play_failed')
  AND NOT (name = 'home_failed' AND json_extract(detail,'$.code') LIKE 'up:ok%')
GROUP BY 1, 2, 3`;

const output = execFileSync('npx', ['wrangler', 'd1', 'execute', 'plaid-db', '--remote', '--json', '--command', sql], {
  encoding: 'utf8', maxBuffer: 64 << 20,
});
const rows: InstallEvent[] = JSON.parse(output)[0].results;
console.log(betsMarkdown(checkBets(rows, now)));
