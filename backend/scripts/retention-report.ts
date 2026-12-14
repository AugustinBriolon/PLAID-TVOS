/**
 * Pure part of `retention.ts` (ADR 0096): weekly cohorts of installs that played once, and the share still active
 * 1, 7 and 30 days after their first open. Bet X1 passes when D7 ≥ 25 %.
 */

export const DAY_MS = 86_400_000;
export const RETENTION_DAYS = [1, 7, 30] as const;
export const X1_MIN_D7 = 0.25;

export interface InstallEventRow {
  installId: string;
  name: string;
  at: number;
}

export interface Cohort {
  week: string;
  installs: number;
  /** Installs that played once (all of them, measured or not). */
  played: number;
  /** Per day in RETENTION_DAYS: installs that played and were active that day, out of those old enough; null if none are. */
  retained: ({ active: number; eligible: number } | null)[];
}

/** Monday 00:00 UTC of the week holding `at`, as YYYY-MM-DD. */
export function weekOf(at: number): string {
  const day = new Date(at);
  const sinceMonday = (day.getUTCDay() + 6) % 7;
  return new Date(Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), day.getUTCDate() - sinceMonday)).toISOString().slice(0, 10);
}

export function cohorts(rows: InstallEventRow[], now: number): Cohort[] {
  const installs = new Map<string, { opened?: number; played: boolean; active: number[] }>();
  for (const row of rows) {
    const install = installs.get(row.installId) ?? { played: false, active: [] };
    if (row.name === 'first_open') install.opened = Math.min(install.opened ?? Infinity, row.at);
    if (row.name === 'first_play') install.played = true;
    if (row.name === 'day_active') install.active.push(row.at);
    installs.set(row.installId, install);
  }
  // Installs opened before the first `day_active` ever received ran builds that never send it: no return to read.
  const measuredSince = Math.min(...rows.filter((r) => r.name === 'day_active').map((r) => r.at));
  const weeks = new Map<string, Cohort>();
  for (const install of installs.values()) {
    if (install.opened === undefined) continue;
    const opened = install.opened;
    const week = weekOf(opened);
    const cohort = weeks.get(week) ?? { week, installs: 0, played: 0, retained: RETENTION_DAYS.map(() => null) };
    cohort.installs += 1;
    if (install.played) cohort.played += 1;
    if (install.played && opened >= measuredSince) {
      const activeDays = new Set(install.active.map((at) => Math.floor((at - opened) / DAY_MS)));
      RETENTION_DAYS.forEach((n, i) => {
        if (now - opened < (n + 1) * DAY_MS) return; // day n not over yet for this install
        const cell = cohort.retained[i] ?? { active: 0, eligible: 0 };
        cell.eligible += 1;
        if (activeDays.has(n)) cell.active += 1;
        cohort.retained[i] = cell;
      });
    }
    weeks.set(week, cohort);
  }
  return [...weeks.values()].sort((a, b) => a.week.localeCompare(b.week));
}

export function retentionMarkdown(list: Cohort[]): string {
  const cell = (c: Cohort['retained'][number]) =>
    (c && c.eligible ? `${c.active}/${c.eligible} (${((100 * c.active) / c.eligible).toFixed(0)} %)` : '-');
  return [
    `| Week of first open | Installs | Played once | ${RETENTION_DAYS.map((n) => `D${n}`).join(' | ')} |`,
    `|---|---:|---:|${RETENTION_DAYS.map(() => '---:').join('|')}|`,
    ...list.map((c) => `| ${c.week} | ${c.installs} | ${c.played} | ${c.retained.map(cell).join(' | ')} |`),
    '',
    `X1 passes when D7 ≥ ${X1_MIN_D7 * 100} % of installs that played once. Days count from the first open, in 24 h steps.`,
  ].join('\n');
}
