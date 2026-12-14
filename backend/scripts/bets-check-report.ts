/**
 * Pure part of `bets-check.ts` (ADR 0095): decides whether bets N1 and N2 of the product audit pass, from one row per
 * install and event name. The feature freeze (N4) ends when both pass.
 */

export const DAY_MS = 86_400_000;
export const WINDOW_DAYS = 14;
export const N1_MAX_DEGRADED = 0.05;
export const N2_MIN_PLAYED = 0.4;

/** First time an install sent an event, and whether any of its events carried an account. */
export interface InstallEvent {
  installId: string;
  platform: string;
  name: string;
  firstAt: number;
  signed: number;
}

export interface BetResult {
  bet: 'N1' | 'N2';
  rule: string;
  part: number;
  whole: number;
  pass: boolean;
}

/** Installs first opened in the last 14 days, minus the last day so each one had 24 h to play. */
export function windowStart(now: number) {
  return { from: now - (WINDOW_DAYS + 1) * DAY_MS, to: now - DAY_MS };
}

export function checkBets(rows: InstallEvent[], now: number): BetResult[] {
  const { from, to } = windowStart(now);
  const installs = new Map<string, { platform: string; signed: boolean; at: Record<string, number> }>();
  for (const row of rows) {
    const install = installs.get(row.installId) ?? { platform: row.platform, signed: false, at: {} };
    install.signed ||= Boolean(row.signed);
    install.at[row.name] = Math.min(install.at[row.name] ?? Infinity, row.firstAt);
    installs.set(row.installId, install);
  }
  const fresh = [...installs.values()].filter((i) => i.at.first_open >= from && i.at.first_open < to);
  const degraded = fresh.filter((i) => i.at.home_failed !== undefined).length;
  const anonymousPhones = fresh.filter((i) => i.platform === 'ios' && !i.signed);
  const played = anonymousPhones.filter((i) => i.at.first_play !== undefined && i.at.first_play - i.at.first_open <= DAY_MS);
  return [
    {
      bet: 'N1', rule: `home_failed installs ≤ ${N1_MAX_DEGRADED * 100} % of new installs`,
      part: degraded, whole: fresh.length, pass: fresh.length > 0 && degraded <= N1_MAX_DEGRADED * fresh.length,
    },
    {
      bet: 'N2', rule: `first play within 24 h ≥ ${N2_MIN_PLAYED * 100} % of anonymous iPhone installs`,
      part: played.length, whole: anonymousPhones.length,
      pass: anonymousPhones.length > 0 && played.length >= N2_MIN_PLAYED * anonymousPhones.length,
    },
  ];
}

export function betsMarkdown(results: BetResult[]): string {
  const share = (r: BetResult) => (r.whole ? `${((100 * r.part) / r.whole).toFixed(0)} %` : '-');
  const freeze = results.every((r) => r.pass) ? 'N4 freeze can end' : 'N4 freeze holds';
  return [
    `| Bet | Rule (last ${WINDOW_DAYS} days) | Measured | Result |`,
    '|---|---|---|---|',
    ...results.map((r) => `| ${r.bet} | ${r.rule} | ${r.part} / ${r.whole} (${share(r)}) | ${r.pass ? 'pass' : 'fail'} |`),
    '',
    freeze,
  ].join('\n');
}
