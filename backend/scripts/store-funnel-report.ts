/**
 * Pure part of `store-funnel.ts` (ADR 0093): turns the tab-separated App Store Connect analytics reports into a weekly
 * store funnel (impressions → product page views → first-time downloads) and first-time downloads per campaign.
 * Columns are read by header name; a missing column throws with the header Apple sent, so a format change is loud.
 */

export type Rows = Record<string, string>[];

export interface FunnelWeek {
  week: string;
  impressions: number;
  pageViews: number;
  firstDownloads: number;
}

export interface CampaignWeek {
  week: string;
  sourceType: string;
  campaign: string;
  firstDownloads: number;
}

export function parseReport(text: string, required: string[]): Rows {
  const [headerLine, ...lines] = text.trim().split(/\r?\n/);
  const header = (headerLine ?? '').split('\t');
  const missing = required.filter((column) => !header.includes(column));
  if (missing.length) throw new Error(`missing columns ${missing.join(', ')}; header: ${header.join(' | ')}`);
  return lines.map((line) => {
    const cells = line.split('\t');
    return Object.fromEntries(header.map((column, i) => [column, cells[i] ?? '']));
  });
}

export const DISCOVERY_COLUMNS = ['Date', 'Event', 'Counts'];
export const DOWNLOAD_COLUMNS = ['Date', 'Download Type', 'Source Type', 'Campaign', 'Counts'];

const count = (row: Record<string, string>) => Number(row.Counts) || 0;
const isFirstDownload = (row: Record<string, string>) => row['Download Type'].toLowerCase().startsWith('first-time');

export function weeklyFunnel(discovery: Rows, downloads: Rows): FunnelWeek[] {
  const weeks = new Map<string, FunnelWeek>();
  const week = (date: string) => {
    let entry = weeks.get(date);
    if (!entry) weeks.set(date, (entry = { week: date, impressions: 0, pageViews: 0, firstDownloads: 0 }));
    return entry;
  };
  for (const row of discovery) {
    const event = row.Event.toLowerCase();
    if (event === 'impression') week(row.Date).impressions += count(row);
    if (event === 'page view') week(row.Date).pageViews += count(row);
  }
  for (const row of downloads.filter(isFirstDownload)) week(row.Date).firstDownloads += count(row);
  return [...weeks.values()].sort((a, b) => a.week.localeCompare(b.week));
}

export function campaignDownloads(downloads: Rows): CampaignWeek[] {
  const totals = new Map<string, CampaignWeek>();
  for (const row of downloads.filter(isFirstDownload)) {
    const campaign = row.Campaign || '-';
    const key = `${row.Date}\t${row['Source Type']}\t${campaign}`;
    const entry = totals.get(key) ?? { week: row.Date, sourceType: row['Source Type'], campaign, firstDownloads: 0 };
    entry.firstDownloads += count(row);
    totals.set(key, entry);
  }
  return [...totals.values()].sort((a, b) => a.week.localeCompare(b.week) || b.firstDownloads - a.firstDownloads);
}

const rate = (part: number, whole: number) => (whole ? `${((100 * part) / whole).toFixed(1)} %` : '-');

export function funnelMarkdown(funnel: FunnelWeek[], campaigns: CampaignWeek[]): string {
  return [
    '| Week | Impressions | Page views | First downloads | View rate | Download rate |',
    '|---|---:|---:|---:|---:|---:|',
    ...funnel.map((w) =>
      `| ${w.week} | ${w.impressions} | ${w.pageViews} | ${w.firstDownloads} | ${rate(w.pageViews, w.impressions)} | ${rate(w.firstDownloads, w.pageViews)} |`),
    '',
    '| Week | Source type | Campaign | First downloads |',
    '|---|---|---|---:|',
    ...campaigns.map((c) => `| ${c.week} | ${c.sourceType} | ${c.campaign} | ${c.firstDownloads} |`),
  ].join('\n');
}
