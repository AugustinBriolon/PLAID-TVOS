import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  DISCOVERY_COLUMNS, DOWNLOAD_COLUMNS, campaignDownloads, funnelMarkdown, parseReport, weeklyFunnel,
} from '../scripts/store-funnel-report.ts';

const tsv = (...lines: string[][]) => lines.map((cells) => cells.join('\t')).join('\n');

const discovery = parseReport(tsv(
  ['Date', 'App Name', 'Event', 'Page Type', 'Counts'],
  ['2026-12-14', 'Plaid', 'Impression', 'Search', '300'],
  ['2026-12-14', 'Plaid', 'Impression', 'Browse', '100'],
  ['2026-12-14', 'Plaid', 'Page view', 'Product page', '40'],
  ['2026-12-14', 'Plaid', 'Tap', 'Search', '9'],
  ['2026-12-07', 'Plaid', 'Page view', 'Product page', '10'],
), DISCOVERY_COLUMNS);

const downloads = parseReport(tsv(
  ['Date', 'Download Type', 'Source Type', 'Campaign', 'Counts'],
  ['2026-12-14', 'First-time download', 'Web referrer', 'sagas-matrix', '3'],
  ['2026-12-14', 'First-time download', 'Web referrer', 'sagas-matrix', '2'],
  ['2026-12-14', 'First-time download', 'App Store search', '', '5'],
  ['2026-12-14', 'Redownload', 'Web referrer', 'sagas-matrix', '7'],
), DOWNLOAD_COLUMNS);

test('the funnel counts impressions, page views and first-time downloads per week', () => {
  assert.deepEqual(weeklyFunnel(discovery, downloads), [
    { week: '2026-12-07', impressions: 0, pageViews: 10, firstDownloads: 0 },
    { week: '2026-12-14', impressions: 400, pageViews: 40, firstDownloads: 10 },
  ]);
});

test('first-time downloads are split by source and campaign, redownloads left out', () => {
  assert.deepEqual(campaignDownloads(downloads), [
    { week: '2026-12-14', sourceType: 'Web referrer', campaign: 'sagas-matrix', firstDownloads: 5 },
    { week: '2026-12-14', sourceType: 'App Store search', campaign: '-', firstDownloads: 5 },
  ]);
});

test('the table shows conversion rates and never divides by zero', () => {
  const table = funnelMarkdown(weeklyFunnel(discovery, downloads), []);
  assert.match(table, /\| 2026-12-14 \| 400 \| 40 \| 10 \| 10\.0 % \| 25\.0 % \|/);
  assert.match(table, /\| 2026-12-07 \| 0 \| 10 \| 0 \| - \| 0\.0 % \|/);
});

test('a report without an expected column fails with the header Apple sent', () => {
  assert.throws(() => parseReport('Date\tCounts\n2026-12-14\t1', DOWNLOAD_COLUMNS), /missing columns Download Type.*header: Date \| Counts/);
});
