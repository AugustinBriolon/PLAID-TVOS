import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DAY_MS, type InstallEventRow, cohorts, retentionMarkdown, weekOf } from '../scripts/retention-report.ts';

const opened = Date.UTC(2026, 11, 16, 20); // Wednesday 2026-12-16
const row = (installId: string, name: string, days: number): InstallEventRow => ({ installId, name, at: opened + days * DAY_MS });

test('a cohort is the Monday of the first open, in UTC', () => {
  assert.equal(weekOf(opened), '2026-12-14');
  assert.equal(weekOf(Date.UTC(2026, 11, 14, 0)), '2026-12-14');
  assert.equal(weekOf(Date.UTC(2026, 11, 13, 23)), '2026-12-07');
});

test('retention counts installs that played and came back on day 1, 7 and 30', () => {
  const rows = [
    row('loyal', 'first_open', 0), row('loyal', 'first_play', 0.1), row('loyal', 'day_active', 0),
    row('loyal', 'day_active', 1.5), row('loyal', 'day_active', 7.2),
    row('gone', 'first_open', 0), row('gone', 'first_play', 0.2), row('gone', 'day_active', 0),
    row('browser', 'first_open', 0), row('browser', 'day_active', 7),
    row('orphan', 'day_active', 3),
  ];
  const [week] = cohorts(rows, opened + 10 * DAY_MS);
  assert.deepEqual(week, {
    week: '2026-12-14', installs: 3, played: 2,
    retained: [{ active: 1, eligible: 2 }, { active: 1, eligible: 2 }, null],
  });
});

test('a day not over yet is not counted against the cohort', () => {
  const rows = [row('new', 'first_open', 0), row('new', 'first_play', 0)];
  const [week] = cohorts(rows, opened + 1.5 * DAY_MS);
  assert.deepEqual(week.retained, [null, null, null]);
  assert.match(retentionMarkdown([week]), /\| 2026-12-14 \| 1 \| 1 \| - \| - \| - \|/);
});

test('installs opened before any day_active was received are not measured', () => {
  const rows = [row('old', 'first_open', -5), row('old', 'first_play', -5), row('new', 'first_open', 0),
    row('new', 'first_play', 0), row('new', 'day_active', 0)];
  const [week] = cohorts(rows, opened + 10 * DAY_MS).filter((c) => c.week === '2026-12-07');
  assert.deepEqual([week.played, week.retained], [1, [null, null, null]]);
  assert.deepEqual(cohorts(rows.slice(0, 2), opened + 10 * DAY_MS)[0].retained, [null, null, null]);
});

test('the table shows shares with their counts', () => {
  const table = retentionMarkdown([{ week: '2026-12-14', installs: 5, played: 4, retained: [{ active: 1, eligible: 4 }, null, null] }]);
  assert.match(table, /\| 2026-12-14 \| 5 \| 4 \| 1\/4 \(25 %\) \| - \| - \|/);
});
