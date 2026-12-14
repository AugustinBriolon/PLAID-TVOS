/**
 * Pure part of `bets-check.ts` (ADR 0095, 0097): decides whether bets N1, N2 and X2 of the product audit pass. N1 and
 * N2 come from one row per install and event name; the feature freeze (N4) ends when both pass. X2 comes from the real
 * sales and the entitlement each one opened.
 */

export const DAY_MS = 86_400_000;
export const WINDOW_DAYS = 14;
export const N1_MAX_DEGRADED = 0.05;
export const N2_MIN_PLAYED = 0.4;
export const X2_MIN_SALES = 10;
/** A paid period counts as renewed once the entitlement runs a week past the end of the period first paid. */
export const RENEWAL_SLACK_MS = 7 * DAY_MS;
const PERIOD_MS = { monthly: 31 * DAY_MS, yearly: 366 * DAY_MS };

/** First time an install sent an event, and whether any of its events carried an account. */
export interface InstallEvent {
  installId: string;
  platform: string;
  name: string;
  firstAt: number;
  signed: number;
}

/** A real (not test, not free-trial) `sale`, with the expiry of the entitlement it opened if that one is still held. */
export interface RealSale {
  productId: string;
  saleAt: number;
  expiresAt: number | null;
}

export interface BetResult {
  bet: 'N1' | 'N2' | 'X2';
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

export function checkSales(sales: RealSale[]): BetResult[] {
  const renewed = sales.filter((s) => {
    const period = s.productId.endsWith('.yearly') ? PERIOD_MS.yearly : PERIOD_MS.monthly;
    return s.expiresAt !== null && s.expiresAt > s.saleAt + period + RENEWAL_SLACK_MS;
  }).length;
  return [
    {
      bet: 'X2', rule: `real sales ≥ ${X2_MIN_SALES} by 2027-02-28 (all time)`,
      part: sales.length, whole: X2_MIN_SALES, pass: sales.length >= X2_MIN_SALES,
    },
    { bet: 'X2', rule: 'real sales renewed at least once ≥ 1', part: renewed, whole: sales.length, pass: renewed >= 1 },
  ];
}

export function betsMarkdown(results: BetResult[]): string {
  const share = (r: BetResult) => (r.whole ? `${((100 * r.part) / r.whole).toFixed(0)} %` : '-');
  const freeze = results.filter((r) => r.bet !== 'X2').every((r) => r.pass) ? 'N4 freeze can end' : 'N4 freeze holds';
  return [
    `| Bet | Rule (N1, N2: last ${WINDOW_DAYS} days) | Measured | Result |`,
    '|---|---|---|---|',
    ...results.map((r) => `| ${r.bet} | ${r.rule} | ${r.part} / ${r.whole} (${share(r)}) | ${r.pass ? 'pass' : 'fail'} |`),
    '',
    freeze,
  ].join('\n');
}
