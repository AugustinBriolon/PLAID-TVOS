/**
 * Weekly App Store funnel from the App Store Connect analytics reports (ADR 0093):
 *   cd backend && node scripts/store-funnel.ts
 * Needs `asc` signed in. Downloads every weekly segment of the discovery and downloads reports into a private temporary
 * folder, checks each file's size and MD5 against Apple's inventory, then prints Markdown tables (counts only).
 */

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { gunzipSync } from 'node:zlib';
import {
  DISCOVERY_COLUMNS, DOWNLOAD_COLUMNS, type Rows, campaignDownloads, funnelMarkdown, parseReport, weeklyFunnel,
} from './store-funnel-report.ts';

const REQUEST_ID = '35a40b55-f7c3-48de-97a1-43cf5b8d28d9'; // ONGOING request created 2026-12-14
const DISCOVERY = 'App Store Discovery and Engagement Standard';
const DOWNLOADS = 'App Downloads Detailed';

interface Segment { id: string; checksum: string; sizeInBytes: number }
interface Instance { id: string; granularity?: string; segments?: Segment[] }
interface Report { name: string; instances?: Instance[] }

process.umask(0o077);
const dir = mkdtempSync(join(tmpdir(), 'plaid-store-funnel-'));
const asc = (...args: string[]) => execFileSync('asc', ['analytics', ...args], { encoding: 'utf8', maxBuffer: 64 << 20 });

const inventory: { data: Report[] } = JSON.parse(asc(
  'view', '--request-id', REQUEST_ID, '--granularity', 'WEEKLY', '--paginate', '--include-segments', '--output', 'json',
));

function reportRows(name: string, columns: string[]): Rows {
  const instances = inventory.data.find((report) => report.name === name)?.instances ?? [];
  if (!instances.length) throw new Error(`no weekly data yet for "${name}"`);
  return instances.flatMap((instance) => (instance.segments ?? []).flatMap((segment) => {
    const file = join(dir, `${segment.id}.txt.gz`);
    asc('download', '--request-id', REQUEST_ID, '--instance-id', instance.id, '--segment-id', segment.id, '--output', file);
    const bytes = readFileSync(file);
    const md5 = createHash('md5').update(bytes).digest('hex');
    if (bytes.length !== Number(segment.sizeInBytes) || md5 !== segment.checksum.toLowerCase()) {
      throw new Error(`segment ${segment.id} failed verification (kept in ${dir})`);
    }
    return parseReport(gunzipSync(bytes).toString('utf8'), columns);
  }));
}

const discovery = reportRows(DISCOVERY, DISCOVERY_COLUMNS);
const downloads = reportRows(DOWNLOADS, DOWNLOAD_COLUMNS);
console.log(funnelMarkdown(weeklyFunnel(discovery, downloads), campaignDownloads(downloads)));
console.error(`verified segments kept in ${dir}`);
