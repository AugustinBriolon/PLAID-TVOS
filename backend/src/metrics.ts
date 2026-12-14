/**
 * Launch measurements (ADR 0038): a small event log, and the figures the admin reads from it. Recording never
 * throws: a failed insert must not undo a sale or a sign-in.
 */
import { json } from './shared.ts';
import { alertOwner } from './alerts.ts';
import type { Env } from './shared.ts';

export type EventName = 'sale' | 'checkout_started' | 'limit_kick' | 'paywall_view' | 'first_open' | 'first_play' | 'play_failed' | 'home_failed' | 'day_active' | 'cap_reached';

/** What an app may report at `POST /api/events/<key>` (ADR 0038, 0056): the steps of the launch funnel. */
export const APP_EVENTS: Record<string, EventName> = {
  paywall: 'paywall_view',
  'first-open': 'first_open',
  'first-play': 'first_play',
  'play-failed': 'play_failed',
  'home-failed': 'home_failed',
  // Once per install and local day, for retention cohorts (ADR 0096).
  'day-active': 'day_active',
};

/** App events an hour, all senders together: beyond it they are dropped, so nobody can fill the table or bend the figures far. */
export const APP_EVENTS_PER_HOUR = 3000;

/** Whether one more event sent by an app may be stored. The first refusal of the hour tells the owner. */
export async function appEventsAllowed(env: Env, now = Date.now()): Promise<boolean> {
  const names = Object.values(APP_EVENTS).map((n) => `'${n}'`).join(', ');
  const row: any = await env.DB.prepare(`SELECT COUNT(*) AS n FROM events WHERE at_ms >= ? AND name IN (${names})`).bind(now - 3_600_000).first();
  if (Number(row?.n ?? 0) < APP_EVENTS_PER_HOUR) return true;
  await noteCapReached(env, 'events', 3_600_000, now);
  return false;
}

const CAP_MESSAGES = {
  events: `Plus de ${APP_EVENTS_PER_HOUR} mesures envoyées par les apps en une heure : les suivantes sont ignorées pendant l’heure. Possible envoi en masse.`,
  reports: 'Plafond des signalements anonymes atteint pour 24 h : les suivants sont refusés, ceux des comptes connectés passent toujours. Possible spam.',
  cast_reports: 'Plafond des diagnostics de cast atteint pour 24 h (tous comptes confondus) : les suivants sont refusés. Possible envoi en masse.',
};

/** Records that a ceiling was hit and alerts the owner, once per `windowMs` and ceiling (ADR 0058). */
export async function noteCapReached(env: Env, cap: keyof typeof CAP_MESSAGES, windowMs: number, now = Date.now()): Promise<void> {
  const last: any = await env.DB.prepare(
    "SELECT COUNT(*) AS n FROM events WHERE name = 'cap_reached' AND json_extract(detail, '$.cap') = ? AND at_ms >= ?"
  ).bind(cap, now - windowMs).first();
  if (Number(last?.n ?? 0) > 0) return;
  await recordEvent(env, 'cap_reached', null, { cap });
  console.error(JSON.stringify({ cap_reached: cap }));
  const text = `⚠️ Plaid · Plafond atteint\n${CAP_MESSAGES[cap]}`;
  await alertOwner(env, { html: text.replace(/&/g, '&amp;').replace(/</g, '&lt;'), plain: text });
}

/**
 * One install counts once: an event carries the app's random install id, so a thousand sends from one install
 * add one (ADR 0058). Events from builds without the id count each.
 */
const INSTALL = "COALESCE(json_extract(detail, '$.installId'), 'row:' || rowid)";

export async function recordEvent(env: Env, name: EventName, accountId: string | null, detail: Record<string, unknown> = {}): Promise<void> {
  try {
    await env.DB.prepare('INSERT INTO events (name, account_id, detail, at_ms) VALUES (?, ?, ?, ?)')
      .bind(name, accountId, JSON.stringify(detail), Date.now()).run();
  } catch (error) {
    console.error(JSON.stringify({ metrics: 'record_failed', name, error: String(error) }));
  }
}

/** Figures for the last `days` days. Test purchases (TestFlight, Stripe test) are counted apart. */
export async function metrics(env: Env, days: number, now = Date.now()): Promise<Response> {
  const since = now - days * 86_400_000;
  const row: any = await env.DB.prepare(
    `SELECT
       (SELECT COUNT(*) FROM accounts WHERE created_at >= datetime(? / 1000, 'unixepoch')) AS new_accounts,
       (SELECT COUNT(*) FROM events WHERE name = 'sale' AND at_ms >= ? AND json_extract(detail, '$.test') = 0 AND IFNULL(json_extract(detail, '$.trial'), 0) = 0) AS sales,
       (SELECT COUNT(*) FROM events WHERE name = 'sale' AND at_ms >= ? AND json_extract(detail, '$.test') = 0 AND IFNULL(json_extract(detail, '$.trial'), 0) = 0 AND json_extract(detail, '$.productId') LIKE 'plaid.pro.%') AS pro_sales,
       (SELECT COUNT(DISTINCT account_id) FROM events WHERE name = 'sale' AND at_ms >= ? AND json_extract(detail, '$.test') = 0 AND IFNULL(json_extract(detail, '$.trial'), 0) = 0) AS paying_accounts,
       (SELECT COUNT(*) FROM events WHERE name = 'sale' AND at_ms >= ? AND json_extract(detail, '$.test') = 1) AS test_sales,
       (SELECT COUNT(*) FROM events WHERE name = 'sale' AND at_ms >= ? AND json_extract(detail, '$.test') = 0 AND json_extract(detail, '$.trial') = 1) AS trials,
       (SELECT COUNT(*) FROM events WHERE name = 'checkout_started' AND at_ms >= ?) AS checkouts_started,
       (SELECT COUNT(*) FROM events WHERE name = 'paywall_view' AND at_ms >= ?) AS paywall_views,
       (SELECT COUNT(*) FROM events WHERE name = 'limit_kick' AND at_ms >= ?) AS limit_kicks,
       (SELECT COUNT(DISTINCT ${INSTALL}) FROM events WHERE name = 'first_open' AND at_ms >= ?) AS first_opens,
       (SELECT COUNT(DISTINCT ${INSTALL}) FROM events WHERE name = 'first_play' AND at_ms >= ?) AS first_plays,
       (SELECT COUNT(*) FROM events WHERE name = 'play_failed' AND at_ms >= ?) AS play_failures`
  ).bind(...Array(12).fill(since)).first();
  const ratio = (part: number, whole: number) => (whole > 0 ? Math.round((part / whole) * 100) : null);
  // Why homes failed to load, most frequent first: the reason an app reports with `home-failed` (ADR 0057).
  // Same for playback since ADR 0065 (`play-failed` carries the cause: notice, link:403, ext_down, cut…).
  const failureCodes = async (name: EventName) => {
    const rows = await env.DB.prepare(
      `SELECT IFNULL(json_extract(detail, '$.code'), '?') AS code, COUNT(*) AS n FROM events
       WHERE name = ? AND at_ms >= ? GROUP BY code ORDER BY n DESC, code LIMIT 5`
    ).bind(name, since).all();
    return (rows.results as any[]).map((r) => ({ code: r.code, count: Number(r.n) }));
  };
  const newReports: any = await env.DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE status = 'new'").first();
  return json({
    daily: await dailySeries(env, days, now),
    homeFailures: await failureCodes('home_failed'),
    playFailureCodes: await failureCodes('play_failed'),
    // Reports nobody has looked at yet, whatever their age.
    newReports: Number(newReports?.n ?? 0),
    days,
    newAccounts: row.new_accounts,
    sales: row.sales,
    payingAccounts: row.paying_accounts,
    // Paying accounts over accounts created in the window: a launch proxy, not a cohort.
    conversionPercent: ratio(row.paying_accounts, row.new_accounts),
    proSharePercent: ratio(row.pro_sales, row.sales),
    testSales: row.test_sales,
    // Free weeks started; their conversion to paid shows in App Store Connect and Stripe (ADR 0039).
    trials: row.trials,
    checkoutsStarted: row.checkouts_started,
    paywallViews: row.paywall_views,
    limitKicks: row.limit_kicks,
    // The launch funnel (ADR 0056): installs that opened the app, then played something; failures are playbacks no source could open.
    firstOpens: row.first_opens,
    firstPlays: row.first_plays,
    firstPlayPercent: ratio(row.first_plays, row.first_opens),
    playFailures: row.play_failures,
  });
}

const DAILY_EVENTS: Record<string, string> = { first_open: 'firstOpens', first_play: 'firstPlays', paywall_view: 'paywallViews', sale: 'sales' };

/** One row per UTC day of the window, oldest first, zeros included: what the dashboard's day chart draws. */
export async function dailySeries(env: Env, days: number, now = Date.now()): Promise<Record<string, number | string>[]> {
  const since = now - days * 86_400_000;
  const [events, accounts] = await Promise.all([
    env.DB.prepare(
      `SELECT date(at_ms / 1000, 'unixepoch') AS day, name,
         CASE WHEN name IN ('first_open', 'first_play') THEN COUNT(DISTINCT ${INSTALL}) ELSE COUNT(*) END AS n FROM events
       WHERE at_ms >= ? AND (name IN ('first_open', 'first_play', 'paywall_view')
         OR (name = 'sale' AND json_extract(detail, '$.test') = 0 AND IFNULL(json_extract(detail, '$.trial'), 0) = 0))
       GROUP BY day, name`
    ).bind(since).all(),
    env.DB.prepare(
      `SELECT date(created_at) AS day, COUNT(*) AS n FROM accounts WHERE created_at >= datetime(? / 1000, 'unixepoch') GROUP BY day`
    ).bind(since).all(),
  ]);
  const byDay = new Map<string, Record<string, number | string>>();
  for (let i = days - 1; i >= 0; i--) {
    const day = new Date(now - i * 86_400_000).toISOString().slice(0, 10);
    byDay.set(day, { day, firstOpens: 0, newAccounts: 0, firstPlays: 0, paywallViews: 0, sales: 0 });
  }
  for (const row of events.results as any[]) {
    const entry = byDay.get(row.day);
    if (entry) entry[DAILY_EVENTS[row.name]] = Number(row.n);
  }
  for (const row of accounts.results as any[]) {
    const entry = byDay.get(row.day);
    if (entry) entry.newAccounts = Number(row.n);
  }
  return [...byDay.values()];
}
