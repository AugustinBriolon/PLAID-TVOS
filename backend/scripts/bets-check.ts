/**
 * Says whether audit bets N1, N2 and X2 pass, so whether the N4 feature freeze can end (ADR 0095, 0097):
 *   cd backend && node scripts/bets-check.ts
 * Two read-only queries on production D1 through wrangler; prints a Markdown table, counts only.
 */

import { execFileSync } from 'node:child_process';
import { type InstallEvent, type RealSale, betsMarkdown, checkBets, checkSales, windowStart } from './bets-check-report.ts';

const now = Date.now();
// Recoveries (`up:ok…`, ADR 0091) are reported as home_failed but are not a degraded home.
const sql = `SELECT json_extract(detail,'$.installId') installId, json_extract(detail,'$.platform') platform, name,
  min(at_ms) firstAt, max(account_id IS NOT NULL) signed
FROM events
WHERE at_ms >= ${windowStart(now).from} AND detail LIKE '%installId%'
  AND name IN ('first_open','first_play','home_failed','paywall_view','play_failed')
  AND NOT (name = 'home_failed' AND json_extract(detail,'$.code') LIKE 'up:ok%')
GROUP BY 1, 2, 3`;

// Real sales (not sandbox, not a free week) and, when still held, the entitlement each one opened.
const salesSql = `SELECT json_extract(e.detail,'$.productId') productId, e.at_ms saleAt, n.expires_at_ms expiresAt
FROM events e LEFT JOIN entitlements n ON n.account_id = e.account_id
  AND n.source = json_extract(e.detail,'$.source') AND n.product_id = json_extract(e.detail,'$.productId')
WHERE e.name = 'sale' AND json_extract(e.detail,'$.test') = 0 AND IFNULL(json_extract(e.detail,'$.trial'), 0) = 0`;

const d1 = <Row>(command: string): Row[] => JSON.parse(execFileSync('npx',
  ['wrangler', 'd1', 'execute', 'plaid-db', '--remote', '--json', '--command', command],
  { encoding: 'utf8', maxBuffer: 64 << 20 }))[0].results;

console.log(betsMarkdown([...checkBets(d1<InstallEvent>(sql), now), ...checkSales(d1<RealSale>(salesSql))]));
