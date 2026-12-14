import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DAY_MS, type InstallEvent, betsMarkdown, checkBets, checkSales } from '../scripts/bets-check-report.ts';

const now = 100 * DAY_MS;
const open = (installId: string, daysAgo: number, platform = 'ios', signed = 0): InstallEvent =>
  ({ installId, platform, name: 'first_open', firstAt: now - daysAgo * DAY_MS, signed });
const event = (installId: string, name: string, firstAt: number, signed = 0): InstallEvent =>
  ({ installId, platform: 'ios', name, firstAt, signed });

test('N1 counts degraded homes among installs first opened in the window', () => {
  const rows = [open('a', 3), open('b', 4, 'tvos'), event('b', 'home_failed', now - 4 * DAY_MS), open('old', 30),
    event('old', 'home_failed', now - 30 * DAY_MS), open('today', 0.5)];
  const [n1] = checkBets(rows, now);
  assert.deepEqual([n1.part, n1.whole, n1.pass], [1, 2, false]);
});

test('N2 counts only anonymous iPhones that played within 24 hours of opening', () => {
  const start = now - 5 * DAY_MS;
  const rows = [
    open('fast', 5), event('fast', 'first_play', start + DAY_MS / 2),
    open('late', 5), event('late', 'first_play', start + 2 * DAY_MS),
    open('signed', 5), event('signed', 'paywall_view', start + 1, 1), event('signed', 'first_play', start + 2),
    open('tv', 5, 'tvos'),
  ];
  const [, n2] = checkBets(rows, now);
  assert.deepEqual([n2.part, n2.whole, n2.pass], [1, 2, true]);
});

test('an empty window passes nothing, so the freeze holds', () => {
  const results = checkBets([], now);
  assert.ok(results.every((r) => !r.pass));
  assert.match(betsMarkdown(results), /\| N1 \| .* \| 0 \/ 0 \(-\) \| fail \|[\s\S]*N4 freeze holds/);
});

test('X2 counts real sales and those whose entitlement ran past the first paid period', () => {
  const sale = now - 40 * DAY_MS;
  const [sales, renewals] = checkSales([
    { productId: 'plaid.pro.monthly', saleAt: sale, expiresAt: sale + 62 * DAY_MS }, // renewed once
    { productId: 'plaid.pro.monthly', saleAt: sale, expiresAt: sale + 31 * DAY_MS }, // first month only
    { productId: 'plaid.ultra.yearly', saleAt: sale, expiresAt: sale + 366 * DAY_MS }, // first year running
    { productId: 'plaid.pro.monthly', saleAt: sale, expiresAt: null }, // switched or gone
  ]);
  assert.deepEqual([sales.part, sales.whole, sales.pass], [4, 10, false]);
  assert.deepEqual([renewals.part, renewals.whole, renewals.pass], [1, 4, true]);
});

test('the freeze depends on N1 and N2 only, not on sales', () => {
  const passing = { bet: 'N1' as const, rule: '', part: 0, whole: 1, pass: true };
  const table = betsMarkdown([passing, { ...passing, bet: 'N2' }, ...checkSales([])]);
  assert.match(table, /N4 freeze can end/);
  assert.match(table, /\| X2 \| real sales ≥ 10 .* \| 0 \/ 10 \(0 %\) \| fail \|/);
});
