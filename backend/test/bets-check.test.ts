import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DAY_MS, type InstallEvent, betsMarkdown, checkBets } from '../scripts/bets-check-report.ts';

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
