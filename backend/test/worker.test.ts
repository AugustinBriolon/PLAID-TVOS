/**
 * Contract tests: the real Worker against the real `schema.sql`, on an in-memory SQLite
 * that mimics the D1 calls the Worker makes. Run with `npm test` (Node ≥ 23, no dependencies).
 */

import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { Script } from 'node:vm';
import worker from '../src/index.ts';
import { sanitizePairCode, renderWebPortal } from '../src/pages/web-portal.ts';
import { renderAdminPortal } from '../src/pages/admin-portal.ts';
import { deviceType } from '../src/admin.ts';
import { resetAdminLoginGate } from '../src/admin.ts';
import { resetPairingGate } from '../src/index.ts';
import { saleMessage } from '../src/alerts.ts';
import { normalizePrefix } from '../src/downloads.ts';
import { cleanLabel, hashPassword, verifyPassword, needsRehash, limitsFor, DEVICE_FAIR_USE_CAP } from '../src/shared.ts';
import { createAppleTestChain, opensslAvailable, transaction } from './apple-chain.ts';

const SCHEMA = readFileSync(new URL('../schema.sql', import.meta.url), 'utf8');
const ADMIN_PASSWORD = 'test-admin-password';
const PEPPER = 'test-pepper';

function createD1(): any {
  const db = new DatabaseSync(':memory:');
  db.exec('PRAGMA foreign_keys = ON;');
  db.exec(SCHEMA);
  const statement = (sql: string, params: any[] = []): any => ({
    sql,
    bind: (...values: any[]) => statement(sql, values),
    first: async () => db.prepare(sql).get(...params) ?? null,
    all: async () => ({ results: db.prepare(sql).all(...params) }),
    run: async () => {
      const changes = Number(db.prepare(sql).run(...params).changes);
      counters.rowsWritten += changes;
      return { meta: { changes } };
    },
  });
  // Like D1: statements run in order, and a SELECT in a batch returns its rows.
  const counters = { rowsWritten: 0 };
  const batch = async (list: any[]) => {
    const out: any[] = [];
    for (const s of list) out.push(/^\s*SELECT/i.test(s.sql) ? await s.all() : await s.run());
    return out;
  };
  return { prepare: (sql: string) => statement(sql), batch, counters };
}

// A throwaway StoreKit certificate chain: the Worker trusts its root instead of Apple's (see apple-chain.ts).
const appleChain = opensslAvailable() ? createAppleTestChain() : null;
const appleTest = (name: string, run: () => Promise<void>) =>
  test(name, { skip: appleChain ? false : 'openssl CLI not available' }, run);
const signed = (overrides: Record<string, unknown> = {}) => appleChain!.sign(transaction(overrides));

let env: any;
beforeEach(() => {
  env = { DB: createD1(), JWT_SECRET: 'test-secret', PASSWORD_PEPPER: PEPPER, ADMIN_PASSWORD, APPLE_ROOT_CA_SHA256: appleChain?.rootSha256 };
  resetAdminLoginGate();
  resetPairingGate();
});

async function call(path: string, options: { method?: string; token?: string; body?: unknown; ip?: string } = {}) {
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  if (options.token) headers.Authorization = `Bearer ${options.token}`;
  if (options.ip) headers['CF-Connecting-IP'] = options.ip;
  const res = await worker.fetch(
    new Request(`https://plaid.test${path}`, {
      method: options.method || (options.body ? 'POST' : 'GET'),
      headers,
      body: options.body ? JSON.stringify(options.body) : undefined,
    }),
    env
  );
  return { status: res.status, data: (await res.json().catch(() => null)) as any, res };
}

async function register(email = 'ana@example.com', password = 'secret123') {
  const { data } = await call('/api/auth/register', { body: { email, password, clientKind: 'browser' } });
  return { token: data.token as string, accountId: data.accountId as string };
}

async function adminToken() {
  const { data } = await call('/api/admin/login', { body: { password: ADMIN_PASSWORD } });
  return data.token as string;
}

test('admin login rejects a wrong password and accepts the configured one', async () => {
  assert.equal((await call('/api/admin/login', { body: { password: 'nope' } })).status, 401);
  const ok = await call('/api/admin/login', { body: { password: ADMIN_PASSWORD } });
  assert.equal(ok.status, 200);
  assert.ok(ok.data.token);
  assert.ok(ok.data.expiresAtMs > Date.now());
});

test('admin login locks after repeated failures', async () => {
  const ip = '203.0.113.9';
  for (let i = 0; i < 5; i++) {
    assert.equal((await call('/api/admin/login', { body: { password: 'nope' }, ip })).status, i === 4 ? 429 : 401);
  }
  const locked = await call('/api/admin/login', { body: { password: ADMIN_PASSWORD }, ip });
  assert.equal(locked.status, 429);
  assert.ok(locked.data.retryAfterS > 0);
  // Another IP is unaffected.
  assert.equal((await call('/api/admin/login', { body: { password: ADMIN_PASSWORD }, ip: '198.51.100.2' })).status, 200);
});

test('download allowlist: prefixes are normalized, served with the account, and only the admin edits them', async () => {
  assert.equal(normalizePrefix(' https://Plaid-TV.pages.dev/demo/manifest.json '), 'https://plaid-tv.pages.dev/demo');
  assert.equal(normalizePrefix('https://ex.org/a/'), 'https://ex.org/a');
  assert.equal(normalizePrefix('http://ex.org/a'), null);
  assert.equal(normalizePrefix('https://user:pw@ex.org/a'), null);
  assert.equal(normalizePrefix('nope'), null);

  const user = await register();
  const admin = await adminToken();
  assert.deepEqual((await call('/api/account', { token: user.token })).data.downloadAllowlist, ['https://plaid-tv.pages.dev/demo']);
  assert.equal((await call('/api/admin/downloads/add', { body: { prefix: 'https://ex.org/x' } })).status, 401);
  assert.equal((await call('/api/admin/downloads/add', { token: admin, body: { prefix: 'ftp://ex.org' } })).status, 400);
  const added = await call('/api/admin/downloads/add', { token: admin, body: { prefix: 'https://ex.org/x/manifest.json' } });
  assert.deepEqual(added.data.prefixes, ['https://ex.org/x', 'https://plaid-tv.pages.dev/demo']);
  await call('/api/admin/downloads/remove', { token: admin, body: { prefix: 'https://plaid-tv.pages.dev/demo' } });
  assert.deepEqual((await call('/api/admin/downloads', { token: admin })).data.prefixes, ['https://ex.org/x']);
  assert.deepEqual((await call('/api/account', { token: user.token })).data.downloadAllowlist, ['https://ex.org/x']);
});

test('launch measurements: checkouts, limit kicks and sales are logged; test sales are counted apart', async () => {
  const user = await register();
  const admin = await adminToken();
  await withStripe(stripeStub, async () => {
    await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.pro.monthly' } });
  });
  // Free allows one Apple device: a second one signs the first out.
  const tv = (deviceName: string) => call('/api/auth/login', { body: { email: 'ana@example.com', password: 'secret123', clientKind: 'tv', deviceName } });
  await tv('Salon');
  await tv('Chambre');
  const sale = (productId: string, test: boolean) => env.DB.prepare("INSERT INTO events (name, account_id, detail, at_ms) VALUES ('sale', ?, ?, ?)")
    .bind(user.accountId, JSON.stringify({ productId, source: 'apple', test }), Date.now()).run();
  await sale('plaid.pro.monthly', false);
  await sale('plaid.ultra.yearly', false);
  await sale('plaid.ultra.monthly', true);

  assert.equal((await call('/api/events/paywall', { body: { platform: 'ios' } })).status, 200);
  await call('/api/events/paywall', { token: user.token, body: { platform: 'tvos' } });
  const views = ((await env.DB.prepare("SELECT account_id, detail FROM events WHERE name = 'paywall_view' ORDER BY rowid").all()).results as any[]);
  assert.deepEqual(views.map((v) => [v.account_id, JSON.parse(v.detail).platform]), [[null, 'ios'], [user.accountId, 'tvos']]);
  const m = (await call('/api/admin/metrics?days=30', { token: admin })).data;
  assert.equal(m.newAccounts, 1);
  assert.equal(m.paywallViews, 2);
  for (const step of ['first-open', 'first-open', 'first-play', 'play-failed']) {
    assert.equal((await call(`/api/events/${step}`, { body: { platform: 'ios' } })).status, 200);
  }
  assert.equal((await call('/api/events/sale', { body: {} })).status, 404);
  const install = '0f1e2d3c-4b5a-4968-8776-655443322110';
  assert.equal((await call('/api/events/day-active', { body: { platform: 'tvos', installId: install } })).status, 200);
  const active: any = await env.DB.prepare("SELECT detail FROM events WHERE name = 'day_active'").first();
  assert.deepEqual(JSON.parse(active.detail), { platform: 'tvos', installId: install });
  const funnel = (await call('/api/admin/metrics?days=30', { token: admin })).data;
  assert.deepEqual([funnel.firstOpens, funnel.firstPlays, funnel.firstPlayPercent, funnel.playFailures], [2, 1, 50, 1]);
  assert.equal(funnel.sales, 2);
  // The day chart: every day of the window, today holding what was just counted (test sales left out).
  assert.equal(funnel.daily.length, 30);
  const today = funnel.daily.at(-1);
  assert.equal(today.day, new Date().toISOString().slice(0, 10));
  assert.deepEqual([today.firstOpens, today.newAccounts, today.firstPlays, today.paywallViews, today.sales], [2, 1, 1, 2, 2]);
  assert.deepEqual(funnel.daily[0].paywallViews, 0);
  assert.equal(funnel.newReports, 0);
  await call('/api/events/home-failed', { body: { platform: 'ios', code: 'url:-1009' } });
  await call('/api/events/home-failed', { body: { platform: 'ios', code: 'url:-1009' } });
  await call('/api/events/home-failed', { body: { platform: 'tvos', code: '<script>' } });
  await call('/api/events/play-failed', { body: { platform: 'tvos', code: 'link:403' } });
  const withCodes = (await call('/api/admin/metrics?days=30', { token: admin })).data;
  const failures = withCodes.homeFailures;
  assert.deepEqual(failures, [{ code: 'url:-1009', count: 2 }, { code: '?', count: 1 }]);
  // Playback failures by cause; the one sent earlier without a code (older builds) counts under « ? ».
  assert.deepEqual(withCodes.playFailureCodes, [{ code: '?', count: 1 }, { code: 'link:403', count: 1 }]);
  assert.equal(m.sales, 2);
  assert.equal(m.payingAccounts, 1);
  assert.equal(m.conversionPercent, 100);
  assert.equal(m.proSharePercent, 50);
  assert.equal(m.testSales, 1);
  assert.equal(m.checkoutsStarted, 1);
  assert.equal(m.limitKicks, 1);
  assert.equal((await call('/api/admin/metrics')).status, 401);
});

test('likes and dislikes sync per profile: the newest write wins, a withdrawn one travels too', async () => {
  const user = await register();
  await call('/api/admin/account/plan', { token: await adminToken(), body: { id: user.accountId, plan: 'pro' } });
  const profile = '3f2504e0-4f89-11d3-9a0c-0305e82c3301';
  const push = (feedback: unknown[], extra = {}) => call('/api/sync/push', { token: user.token, body: { feedback, ...extra } });
  const pulled = async () => ((await call('/api/sync/pull', { token: user.token })).data.feedback as any[])
    .map((r) => [r.profile_id, r.title_id, r.value, r.updated_at_ms, r.item_json]);
  const item = JSON.stringify({ id: 'tt1', name: 'Big Buck Bunny', type: 'movie' });

  assert.equal((await push([
    { profileId: profile.toUpperCase(), itemId: 'tt1', value: 'liked', item, updatedAtMs: 1000 },
    { profileId: profile, itemId: 'tt2', value: 'love', updatedAtMs: 1000 },
  ])).status, 200);
  assert.deepEqual(await pulled(), [[profile, 'tt1', 'liked', 1000, item]]);

  await push([{ profileId: profile, itemId: 'tt1', value: 'disliked', updatedAtMs: 500 }]);
  assert.deepEqual((await pulled())[0].slice(2, 4), ['liked', 1000], 'an older write is ignored');

  await push([{ profileId: profile, itemId: 'tt1', value: null, updatedAtMs: 2000 }]);
  assert.deepEqual(await pulled(), [[profile, 'tt1', null, 2000, item]]);

  await push([], { deletedProfiles: [{ id: profile, deletedAtMs: 3000 }] });
  assert.deepEqual(await pulled(), []);
});

async function syncingUser() {
  const user = await register();
  await call('/api/admin/account/plan', { token: await adminToken(), body: { id: user.accountId, plan: 'pro' } });
  const push = (body: Record<string, unknown>) => call('/api/sync/push', { token: user.token, body });
  const pull = async () => (await call('/api/sync/pull', { token: user.token })).data;
  return { ...user, push, pull };
}

const SYNC_PROFILE = '3f2504e0-4f89-11d3-9a0c-0305e82c3301';

test('progress sync: newest write wins, a newer deletion blocks older writes, a newer write revives', async () => {
  const { push, pull } = await syncingUser();
  const profiles = [{ id: SYNC_PROFILE, name: 'Ana', avatar: { color: 'blue' }, sortOrder: 0 }];
  const progress = (position: number, updatedAtMs: number) =>
    ({ profileId: SYNC_PROFILE.toUpperCase(), videoId: 'tt1', item: { id: 'tt1' }, position, duration: 100, updatedAtMs });
  const rows = async () => (await pull()).progress.map((r: any) => [r.profile_id, r.video_id, r.position, r.updated_at_ms]);

  assert.equal((await push({ profiles, progress: [progress(10, 1000)] })).status, 200);
  assert.deepEqual(await rows(), [[SYNC_PROFILE, 'tt1', 10, 1000]]);

  await push({ progress: [progress(5, 500)] });
  assert.deepEqual(await rows(), [[SYNC_PROFILE, 'tt1', 10, 1000]], 'an older position is ignored');

  await push({ deletedProgress: [{ profileId: SYNC_PROFILE, videoId: 'tt1', deletedAtMs: 800 }] });
  assert.deepEqual(await rows(), [[SYNC_PROFILE, 'tt1', 10, 1000]], 'a deletion older than the row keeps it');
  assert.deepEqual((await pull()).deletedProgress, []);

  await push({ deletedProgress: [{ profileId: SYNC_PROFILE, videoId: 'tt1', deletedAtMs: 2000 }] });
  assert.deepEqual(await rows(), []);
  assert.deepEqual((await pull()).deletedProgress.map((d: any) => d.deleted_at_ms), [2000]);

  await push({ progress: [progress(20, 2000)] });
  assert.deepEqual(await rows(), [], 'a write as old as the deletion stays deleted');

  await push({ progress: [progress(30, 3000)] });
  assert.deepEqual(await rows(), [[SYNC_PROFILE, 'tt1', 30, 3000]], 'a newer write revives the item');
  assert.deepEqual((await pull()).deletedProgress, [], 'and clears its tombstone');
});

test('progress sync replaces a legacy uppercase twin row', async () => {
  const { accountId, push, pull } = await syncingUser();
  await env.DB.prepare('INSERT INTO playback_progress (account_id, profile_id, video_id, item_json, position, duration, updated_at_ms) VALUES (?, ?, ?, ?, ?, ?, ?)')
    .bind(accountId, SYNC_PROFILE.toUpperCase(), 'tt1', '{}', 1, 100, 100).run();
  await push({ progress: [{ profileId: SYNC_PROFILE, videoId: 'tt1', item: '{}', position: 7, duration: 100, updatedAtMs: 200 }] });
  assert.deepEqual((await pull()).progress.map((r: any) => [r.profile_id, r.position]), [[SYNC_PROFILE, 7]]);
});

test('My List sync follows the same tombstone rules', async () => {
  const { push, pull } = await syncingUser();
  const add = (addedAtMs: number) => ({ profileId: SYNC_PROFILE, itemId: 'tt9', item: { id: 'tt9' }, addedAtMs });
  const items = async () => (await pull()).myList.map((r: any) => [r.item_id, r.updated_at_ms]);

  await push({ myList: [add(1000)] });
  assert.deepEqual(await items(), [['tt9', 1000]]);
  await push({ deletedMyList: [{ profileId: SYNC_PROFILE, itemId: 'tt9', deletedAtMs: 500 }] });
  assert.deepEqual(await items(), [['tt9', 1000]], 'an older deletion keeps the item');
  await push({ deletedMyList: [{ profileId: SYNC_PROFILE, itemId: 'tt9', deletedAtMs: 1500 }] });
  assert.deepEqual(await items(), []);
  await push({ myList: [add(1200)] });
  assert.deepEqual(await items(), [], 'an add older than the deletion stays deleted');
  await push({ myList: [add(1600)] });
  assert.deepEqual(await items(), [['tt9', 1600]]);
  assert.deepEqual((await pull()).deletedMyList, []);
});

test('a push writes profiles within the plan cap and nothing for a deleted profile', async () => {
  const { push, pull } = await syncingUser();
  const many = Array.from({ length: 12 }, (_, i) => ({ id: `3f2504e0-4f89-11d3-9a0c-0305e82c33${String(i).padStart(2, '0')}`, name: `P${i}`, avatar: {}, sortOrder: i }));
  await push({ profiles: many });
  const cap = limitsFor('pro').maxProfiles;
  assert.equal((await pull()).profiles.length, Math.min(cap, many.length));

  await push({ deletedProfiles: [{ id: many[0].id, deletedAtMs: 10 }], profiles: [many[0]], myList: [{ profileId: many[0].id, itemId: 'tt1', item: '{}', addedAtMs: 20 }] });
  const after = await pull();
  assert.ok(!after.profiles.some((p: any) => p.id === many[0].id));
  assert.deepEqual(after.myList, []);
});

test('plans: profiles bound the household, Apple devices grow with the plan, the website is never limited', () => {
  assert.deepEqual([limitsFor('free'), limitsFor('pro'), limitsFor('ultra')].map((l) => [l.maxProfiles, l.maxTVSessions, l.maxBrowserSessions]),
    [[1, 1, null], [3, 3, null], [6, null, null]]);
});

test('unlimited is still capped quietly against resold accounts', async () => {
  await register();
  const login = (deviceName: string) => call('/api/auth/login', { body: { email: 'ana@example.com', password: 'secret123', clientKind: 'browser', deviceName } });
  for (let i = 0; i < DEVICE_FAIR_USE_CAP + 2; i++) assert.equal((await login(`Nav ${i}`)).status, 200);
  const open: any = await env.DB.prepare("SELECT COUNT(*) AS n FROM sessions WHERE revoked_at_ms IS NULL AND device_kind = 'browser'").first();
  assert.equal(open.n, DEVICE_FAIR_USE_CAP);
});

test('admin detail shows TV quota and recently revoked overflow sessions', async () => {
  const user = await register();
  const admin = await adminToken();
  await call('/api/auth/login', {
    body: { email: 'ana@example.com', password: 'secret123', clientKind: 'tv', deviceName: 'Salon' },
  });
  await call('/api/auth/login', {
    body: { email: 'ana@example.com', password: 'secret123', clientKind: 'tv', deviceName: 'Chambre' },
  });

  const detail = await call(`/api/admin/account?id=${user.accountId}`, { token: admin });
  assert.equal(detail.status, 200);
  assert.equal(detail.data.plan, 'free');
  assert.equal(detail.data.limits.maxTVSessions, 1);
  assert.equal(detail.data.usage.tv, 1);
  assert.equal(detail.data.devices.filter((d: any) => d.kind === 'tv').length, 1);
  assert.equal(detail.data.devices[0].name, 'Chambre');
  assert.ok(detail.data.recentlyRevoked.some((d: any) => d.name === 'Salon'));
});

test('admin API is disabled when ADMIN_PASSWORD is not set', async () => {
  delete env.ADMIN_PASSWORD;
  assert.equal((await call('/api/admin/login', { body: { password: '' } })).status, 503);
});

test('tokens do not cross the account/admin boundary', async () => {
  const user = await register();
  const admin = await adminToken();
  assert.equal((await call('/api/admin/accounts', { token: user.token })).status, 401);
  assert.equal((await call('/api/account', { token: admin })).status, 401);
  assert.equal((await call('/api/account/profile', { token: admin, body: { name: 'x' } })).status, 401);
  assert.equal((await call('/api/admin/accounts')).status, 401);
});

test('admin lists accounts with counts, totals and search', async () => {
  const ana = await register('ana@example.com');
  await register('bob@example.com');
  await call('/api/account/profile', { token: ana.token, body: { name: 'Ana' } });
  const admin = await adminToken();

  const all = await call('/api/admin/accounts', { token: admin });
  assert.equal(all.status, 200);
  assert.deepEqual(all.data.totals, { accounts: 2, free: 2, pro: 0, ultra: 0, devices: 2 });
  const row = all.data.accounts.find((a: any) => a.email === 'ana@example.com');
  assert.equal(row.profiles, 1);
  assert.equal(row.devices, 1);

  const filtered = await call('/api/admin/accounts?q=BOB', { token: admin });
  assert.deepEqual(filtered.data.accounts.map((a: any) => a.email), ['bob@example.com']);
});

test('the admin names each device by the app or browser and its screen', () => {
  assert.equal(deviceType('tv', 'Apple TV 4K (3e génération)'), 'appletv');
  assert.equal(deviceType('tv', 'Apple TV HD'), 'appletv');
  assert.equal(deviceType('tv', 'iPhone17,1'), 'iphone');
  assert.equal(deviceType('tv', 'iPad16,1'), 'ipad');
  assert.equal(deviceType('browser', 'Safari sur iPhone'), 'phone-browser');
  assert.equal(deviceType('browser', 'Chrome sur Android'), 'phone-browser');
  assert.equal(deviceType('browser', 'Safari sur iPad'), 'tablet-browser');
  assert.equal(deviceType('browser', 'Chrome sur Mac'), 'browser');
  assert.equal(deviceType('tv', null), 'appletv');
});

test('the admin removes a purchase source, but not a web subscription that still bills', async () => {
  const user = await register();
  const admin = await adminToken();
  const insert = (source: string, plan: string, expires: number, sub: string | null = null) => env.DB.prepare(
    'INSERT INTO entitlements (account_id, source, product_id, plan, expires_at_ms, stripe_subscription_id, updated_at_ms) VALUES (?, ?, ?, ?, ?, ?, ?)'
  ).bind(user.accountId, source, `plaid.${plan}.monthly`, plan, expires, sub, Date.now()).run();
  await insert('apple', 'ultra', Date.now() + 86400000);
  await insert('stripe', 'pro', Date.now() + 86400000, 'sub_live');
  await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'pro' } });
  const remove = (source: string) => call('/api/admin/account/source/remove', { token: admin, body: { id: user.accountId, source } });

  const apple = await remove('apple');
  assert.equal(apple.data.plan, 'pro');
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'pro');
  assert.equal((await remove('stripe')).status, 409);
  assert.equal((await remove('apple')).status, 404);
  assert.equal((await remove('nope')).status, 400);
  assert.equal((await call('/api/admin/account/source/remove', { body: { id: user.accountId, source: 'admin' } })).status, 401);
});

test('a grant below a paid plan reports the purchase that keeps the account on it', async () => {
  const user = await register();
  const admin = await adminToken();
  await env.DB.prepare(
    "INSERT INTO entitlements (account_id, source, product_id, plan, expires_at_ms, updated_at_ms) VALUES (?, 'apple', 'plaid.ultra.monthly', 'ultra', ?, ?)"
  ).bind(user.accountId, Date.now() + 86400000, Date.now()).run();
  const res = await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'pro' } });
  assert.equal(res.data.plan, 'ultra');
  assert.equal(res.data.planSource, 'apple');
  const detail = await call(`/api/admin/account?id=${user.accountId}`, { token: admin });
  assert.deepEqual(detail.data.sources.map((x: any) => x.source).sort(), ['admin', 'apple']);
});

test('admin grants a plan that the account then sees, and refuses a past expiry', async () => {
  const user = await register();
  const admin = await adminToken();

  await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'ultra' } });
  const account = await call('/api/account', { token: user.token });
  assert.equal(account.data.plan, 'ultra');
  assert.equal(account.data.limits.maxProfiles, 6);

  const detail = await call(`/api/admin/account?id=${user.accountId}`, { token: admin });
  assert.equal(detail.data.planSource, 'admin.grant');
  assert.deepEqual(detail.data.sources.map((x: any) => [x.source, x.plan, x.active]), [['admin', 'ultra', true]]);

  // A past expiry is refused: the grant is stored without one.
  const past = await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'pro', expiresAtMs: Date.now() - 1000 } });
  assert.equal(past.data.planExpiresAtMs, null);
});

appleTest('an Apple refund or expiry never clears a plan granted by the admin', async () => {
  const user = await register();
  const admin = await adminToken();
  await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'ultra' } });

  const refund = await call('/api/billing/apple', {
    token: user.token,
    body: { signedTransaction: signed({ productId: 'plaid.pro.monthly', revocationDate: Date.now() }) },
  });
  assert.equal(refund.data.plan, 'ultra');

  await call('/api/billing/apple', {
    token: user.token,
    body: { signedTransaction: signed({ productId: 'plaid.ultra.monthly', expiresDate: Date.now() - 1000 }) },
  });
  const account = await call('/api/account', { token: user.token });
  assert.equal(account.data.plan, 'ultra');
});

appleTest('an Apple refund clears the plan bought with that product', async () => {
  const user = await register();
  await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed() } });
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'pro');
  const refund = await call('/api/billing/apple', {
    token: user.token,
    body: { signedTransaction: signed({ revocationDate: Date.now() }) },
  });
  assert.equal(refund.data.plan, 'free');
});

appleTest('a forged StoreKit transaction unlocks nothing', async () => {
  const user = await register();
  const payload = Buffer.from(JSON.stringify(transaction({ productId: 'plaid.ultra.lifetime' }))).toString('base64url');
  const forged = await call('/api/billing/apple', { token: user.token, body: { signedTransaction: `e30.${payload}.sig` } });
  assert.equal(forged.status, 400);

  // Right chain, altered after Apple signed it.
  const [header, , signature] = signed().split('.');
  const tampered = await call('/api/billing/apple', { token: user.token, body: { signedTransaction: `${header}.${payload}.${signature}` } });
  assert.equal(tampered.status, 400);

  // Signed by the Plaid test chain, but the Worker is back on Apple's real root.
  delete env.APPLE_ROOT_CA_SHA256;
  const untrusted = await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed() } });
  assert.equal(untrusted.status, 400);
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free');
});

appleTest('a StoreKit transaction for another app is refused', async () => {
  const user = await register();
  const res = await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed({ bundleId: 'com.example.other' }) } });
  assert.equal(res.status, 400);
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free');
});

test('a sale reads like a receipt: offer, price, channel, mode, short account, date', () => {
  const live = saleMessage({ productId: 'plaid.ultra.monthly', source: 'stripe', environment: 'live', accountId: 'efb2e65a-1234-5678', atMs: Date.UTC(2026, 10, 22, 22, 40) });
  assert.match(live.html, /^<b>🧾 Plaid · Nouvelle vente<\/b>\n<pre>/);
  assert.match(live.plain, /Offre {4}Ultra mensuel/);
  assert.match(live.plain, /Prix {5}7,99 € \/ mois/);
  assert.match(live.plain, /Canal {4}Web · Stripe/);
  assert.match(live.plain, /Mode {5}Réel/);
  assert.match(live.plain, /Compte {3}efb2e65a\n/);
  assert.match(live.plain, /Date {5}22\/11\/2026 23:40/);
  const sandbox = saleMessage({ productId: 'plaid.pro.yearly', source: 'apple', environment: 'Sandbox', accountId: 'x' });
  assert.match(sandbox.plain, /Vente de test[\s\S]*29,99 € \/ an[\s\S]*Test, aucun encaissement/);
  assert.ok(!saleMessage({ productId: '<b>', source: 'apple', accountId: 'x' }).html.includes('<b><b>'), 'values are escaped');
});

test('Telegram gets the HTML receipt; the admin can send a sample', async () => {
  const sent: any[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = (async (_input: any, init: any = {}) => { sent.push(JSON.parse(init.body)); return new Response('{}', { status: 200 }); }) as any;
  env.ALERT_WEBHOOK_URL = 'https://api.telegram.org/botX/sendMessage?chat_id=-1';
  try {
    const res = await call('/api/admin/alert/test', { token: await adminToken(), body: {} });
    assert.equal(res.status, 200);
    assert.equal(sent[0].parse_mode, 'HTML');
    assert.match(sent[0].text, /Exemple de vente/);
    assert.equal(sent[0].content, undefined);
  } finally {
    globalThis.fetch = original;
    delete env.ALERT_WEBHOOK_URL;
  }
  assert.equal((await call('/api/admin/alert/test', { token: await adminToken(), body: {} })).status, 409);
});

appleTest('an App Store free trial is logged as a trial', async () => {
  const user = await register();
  const res = await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed({ productId: 'plaid.ultra.yearly', originalTransactionId: '901', offerType: 1, offerDiscountType: 'FREE_TRIAL' }) } });
  assert.equal(res.data.plan, 'ultra');
  const logged: any = await env.DB.prepare("SELECT detail FROM events WHERE name = 'sale'").first();
  assert.equal(JSON.parse(logged.detail).trial, true);
});

appleTest('the owner is told once about a sale, and a chat service that is down undoes nothing', async () => {
  const user = await register();
  const alerts: any[] = [];
  let down = false;
  const original = globalThis.fetch;
  globalThis.fetch = (async (input: any, init: any = {}) => {
    assert.equal(String(input), 'https://chat.test/hook');
    alerts.push(JSON.parse(init.body));
    return new Response('', { status: down ? 500 : 200 });
  }) as any;
  env.ALERT_WEBHOOK_URL = 'https://chat.test/hook';
  try {
    const buy = (overrides = {}) => call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed({ originalTransactionId: '900', ...overrides }) } });
    await buy();
    await buy(); // the app posts the same purchase at every launch
    assert.equal(alerts.length, 1);
    assert.match(alerts[0].text, /Vente de test/);
    const logged: any = await env.DB.prepare("SELECT detail FROM events WHERE name = 'sale'").first();
    assert.deepEqual(JSON.parse(logged.detail), { productId: 'plaid.pro.monthly', source: 'apple', test: true, trial: false });
    assert.match(alerts[0].text, /Pro mensuel/);
    assert.match(alerts[0].text, /App Store/);
    assert.equal(alerts[0].content, alerts[0].text);
    assert.equal(alerts[0].parse_mode, undefined, 'only Telegram gets HTML');
    assert.ok(!alerts[0].text.includes('@'), 'no e-mail address leaves Plaid');

    down = true;
    const upgrade = await buy({ productId: 'plaid.ultra.yearly' });
    assert.equal(upgrade.data.plan, 'ultra');
    assert.equal(alerts.length, 2);

    // An admin grant is not a sale.
    await call('/api/admin/account/plan', { token: await adminToken(), body: { id: user.accountId, plan: 'ultra' } });
    assert.equal(alerts.length, 2);
  } finally {
    globalThis.fetch = original;
    delete env.ALERT_WEBHOOK_URL;
  }
});

const notification = (type: string, tx: Record<string, unknown> | null, data: Record<string, unknown> = {}) => appleChain!.sign({
  notificationType: type, signedDate: Date.now(),
  data: { bundleId: 'com.h6245.plaid', environment: 'Sandbox', ...(tx ? { signedTransactionInfo: signed(tx) } : {}), ...data },
});
const notify = (signedPayload: unknown) => call('/api/billing/apple/notifications', { body: { signedPayload } });

appleTest('Apple server notifications renew, refund and expire the purchase of the account that claimed it', async () => {
  const user = await register();
  await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed({ originalTransactionId: '555' }) } });
  const plan = async () => (await call('/api/account', { token: user.token })).data;

  const renewedUntil = Date.now() + 60 * 86_400_000;
  assert.equal((await notify(notification('DID_RENEW', { originalTransactionId: '555', expiresDate: renewedUntil }))).status, 200);
  assert.equal((await plan()).planExpiresAtMs, renewedUntil);

  await notify(notification('REFUND', { originalTransactionId: '555', revocationDate: Date.now() }));
  assert.equal((await plan()).plan, 'free');

  // A purchase nobody claimed, and Apple's TEST ping, are acknowledged and change nothing.
  assert.equal((await notify(notification('DID_RENEW', { originalTransactionId: 'unclaimed' }))).status, 200);
  assert.equal((await notify(notification('TEST', null))).status, 200);
  assert.equal((await plan()).plan, 'free');
});

appleTest('a notification Apple did not sign, or for another app, changes nothing', async () => {
  const user = await register();
  await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed({ originalTransactionId: '556' }) } });
  const refund = { originalTransactionId: '556', revocationDate: Date.now() };

  const [header, body] = notification('REFUND', refund).split('.');
  assert.equal((await notify(`${header}.${body}.${'A'.repeat(86)}`)).status, 400);
  assert.equal((await notify(notification('REFUND', refund, { bundleId: 'com.example.other' }))).status, 400);
  // A genuine envelope cannot carry a hand-made transaction.
  const forgedTx = `e30.${Buffer.from(JSON.stringify(transaction(refund))).toString('base64url')}.sig`;
  assert.equal((await notify(notification('REFUND', null, { signedTransactionInfo: forgedTx }))).status, 400);
  assert.equal((await notify(undefined)).status, 400);
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'pro');
});

appleTest('at public launch Sandbox purchases stop unlocking plans', async () => {
  const user = await register();
  env.APPLE_REJECT_SANDBOX = '1';
  try {
    assert.equal((await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed() } })).status, 400);
    // Expected after the switch: acknowledged so Apple stops retrying, and changes nothing.
    assert.equal((await notify(notification('DID_RENEW', {}))).status, 200);
    const production = await call('/api/billing/apple', { token: user.token, body: { signedTransaction: signed({ environment: 'Production', originalTransactionId: '557' }) } });
    assert.equal(production.data.plan, 'pro');
  } finally {
    delete env.APPLE_REJECT_SANDBOX;
  }
});

appleTest('after the launch switch App Review and listed testers can still buy in Sandbox', async () => {
  const review = await register('review@plaid-tv.app');
  const owner = await register('Owner@Example.com');
  const stranger = await register('someone@example.com');
  env.APPLE_REJECT_SANDBOX = '1';
  env.APPLE_SANDBOX_EMAILS = ' owner@example.com ';
  try {
    const reviewBuy = await call('/api/billing/apple', { token: review.token, body: { signedTransaction: signed({ originalTransactionId: '901' }) } });
    assert.equal(reviewBuy.data.plan, 'pro');
    const ownerBuy = await call('/api/billing/apple', { token: owner.token, body: { signedTransaction: signed({ originalTransactionId: '902' }) } });
    assert.equal(ownerBuy.data.plan, 'pro');
    assert.equal((await call('/api/billing/apple', { token: stranger.token, body: { signedTransaction: signed({ originalTransactionId: '903' }) } })).status, 400);
  } finally {
    delete env.APPLE_REJECT_SANDBOX;
    delete env.APPLE_SANDBOX_EMAILS;
  }
});

appleTest('one Apple purchase unlocks one Plaid account only', async () => {
  const first = await register('first@example.com');
  const second = await register('second@example.com');
  const purchase = signed({ originalTransactionId: '777' });

  const claimed = await call('/api/billing/apple', { token: first.token, body: { signedTransaction: purchase } });
  assert.equal(claimed.data.plan, 'pro');

  const replay = await call('/api/billing/apple', { token: second.token, body: { signedTransaction: purchase } });
  assert.equal(replay.status, 409);
  assert.equal(replay.data.code, 'purchase_claimed');
  assert.equal((await call('/api/account', { token: second.token })).data.plan, 'free');

  // The owner can post it again (restore purchases), and the second account can buy its own.
  assert.equal((await call('/api/billing/apple', { token: first.token, body: { signedTransaction: purchase } })).status, 200);
  const own = await call('/api/billing/apple', { token: second.token, body: { signedTransaction: signed({ originalTransactionId: '888' }) } });
  assert.equal(own.data.plan, 'pro');
});

test('admin password reset changes the password and signs every device out', async () => {
  const user = await register('ana@example.com', 'old-password');
  const admin = await adminToken();

  const tooShort = await call('/api/admin/account/password', { token: admin, body: { id: user.accountId, newPassword: '123' } });
  assert.equal(tooShort.status, 400);

  const reset = await call('/api/admin/account/password', { token: admin, body: { id: user.accountId, newPassword: 'new-password' } });
  assert.equal(reset.data.revoked, 1);
  assert.equal((await call('/api/account', { token: user.token })).status, 401);
  assert.equal((await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'old-password' } })).status, 401);
  assert.equal((await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'new-password' } })).status, 200);
});

test('admin signs out one device or all of them', async () => {
  const user = await register();
  const second = await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'secret123', clientKind: 'tv' } });
  const admin = await adminToken();

  const detail = await call(`/api/admin/account?id=${user.accountId}`, { token: admin });
  assert.equal(detail.data.devices.length, 2);
  const tv = detail.data.devices.find((d: any) => d.kind === 'tv');
  await call('/api/admin/account/device/revoke', { token: admin, body: { id: user.accountId, deviceId: tv.id } });
  assert.equal((await call('/api/account', { token: second.data.token })).status, 401);
  assert.equal((await call('/api/account', { token: user.token })).status, 200);

  const all = await call('/api/admin/account/sign-out', { token: admin, body: { id: user.accountId } });
  assert.equal(all.data.revoked, 1);
  assert.equal((await call('/api/account', { token: user.token })).status, 401);
});

test('admin deletes an account and its data', async () => {
  const user = await register();
  await call('/api/account/profile', { token: user.token, body: { name: 'Ana' } });
  const admin = await adminToken();

  assert.equal((await call('/api/admin/account/delete', { token: admin, body: { id: user.accountId } })).status, 200);
  assert.equal((await call(`/api/admin/account?id=${user.accountId}`, { token: admin })).status, 404);
  assert.equal((await env.DB.prepare('SELECT COUNT(*) AS c FROM profiles').first()).c, 0);
  assert.equal((await call('/api/admin/account/delete', { token: admin, body: { id: user.accountId } })).status, 404);
});

test('admin actions write an audit line', async (t) => {
  const user = await register();
  const admin = await adminToken();
  const log = t.mock.method(console, 'log', () => {});
  await call('/api/admin/account/sign-out', { token: admin, body: { id: user.accountId } });
  const line = JSON.parse(log.mock.calls.at(-1)!.arguments[0]);
  assert.equal(line.audit, 'admin');
  assert.equal(line.action, 'sign_out_all');
  assert.equal(line.accountId, user.accountId);
});

test('the pairing code from the URL cannot inject script', () => {
  assert.equal(sanitizePairCode(' plaid-1234 '), 'PLAID-1234');
  assert.equal(sanitizePairCode('";alert(1)//'), '');
  const html = renderWebPortal('</script><script>alert(1)</script>');
  assert.ok(!html.includes('alert(1)'));
  assert.ok(renderWebPortal('PLAID-4821').includes('var PAIR_CODE = "PLAID-4821";'));
});

test('portal and admin pages are served without caching', async () => {
  for (const path of ['/', '/pair?code=PLAID-1234', '/admin']) {
    const res = await worker.fetch(new Request(`https://plaid.test${path}`), env);
    assert.equal(res.status, 200);
    assert.match(res.headers.get('Content-Type') || '', /text\/html/);
    assert.match(res.headers.get('Cache-Control') || '', /no-store/);
    assert.equal(res.headers.get('X-Frame-Options'), 'DENY');
  }
});

test('support and privacy answer with and without the trailing slash, free of ecosystem terms', async () => {
  // The App Store listing points at /support/ on the public domain, which proxies to this Worker.
  for (const path of ['/support', '/support/', '/privacy', '/privacy/']) {
    const res = await worker.fetch(new Request(`https://plaid.test${path}`), env);
    assert.equal(res.status, 200, path);
    const html = await res.text();
    assert.doesNotMatch(html, /stremio|vortx|\bloge\b|add-?ons?\b|debrid|torrent/i, path);
    // Indexed on plaidtv.com only, under the trailing-slash URL the sitemap lists.
    assert.match(html, new RegExp(`<link rel="canonical" href="https://plaidtv\\.com/${path.replace(/\//g, '')}/">`), path);
    assert.match(html, /<meta name="description" content="[^"]{80,155}">/, path);
  }
});

test('the pairing link opens the portal host, or the host in use on a preview', async () => {
  const pairLink = async (host: string) => {
    const res = await worker.fetch(new Request(`https://${host}/api/device/code`, { method: 'POST' }), env);
    return ((await res.json()) as any).verifyUrl as string;
  };
  for (const host of ['plaidtv.com', 'plaid-tv.pages.dev']) assert.match(await pairLink(host), /^https:\/\/app\.plaidtv\.com\/pair\?code=PLAID-\d{4}$/, host);
  assert.match(await pairLink('abc123.plaid-tv.pages.dev'), /^https:\/\/abc123\.plaid-tv\.pages\.dev\/pair\?code=/);
});

test('pages on the old host move to plaidtv.com or the portal host while the API and the demo stay', async () => {
  const page = await worker.fetch(new Request('https://plaid-tv.pages.dev/pair?code=ABC123'), env);
  assert.equal(page.status, 301);
  assert.equal(page.headers.get('Location'), 'https://app.plaidtv.com/pair?code=ABC123');
  assert.equal((await worker.fetch(new Request('https://plaid-tv.pages.dev/support'), env)).headers.get('Location'), 'https://plaidtv.com/support');
  assert.notEqual((await worker.fetch(new Request('https://plaid-tv.pages.dev/api/editorial'), env)).status, 301);
  assert.equal((await worker.fetch(new Request('https://plaid-tv.pages.dev/demo/manifest.json'), env)).status, 200);
  assert.equal((await worker.fetch(new Request('https://abc123.plaid-tv.pages.dev/'), env)).status, 200, 'preview deployments are not redirected');
  assert.equal((await worker.fetch(new Request('https://plaidtv.com/privacy/'), env)).status, 200);
  assert.equal((await worker.fetch(new Request('https://www.plaidtv.com/support/'), env)).headers.get('Location'), 'https://plaidtv.com/support/');
});

test('plaidtv.com/ is the product page; the portal and the admin answer on app.plaidtv.com', async () => {
  const landing = await worker.fetch(new Request('https://plaidtv.com/'), env);
  assert.equal(landing.status, 200);
  assert.match(landing.headers.get('Cache-Control') || '', /public/);
  const html = await landing.text();
  assert.match(html, /<h1 class="display h-hero">Ce soir, on regarde quoi/);
  assert.match(html, /<title>Plaid TV : films et séries pour Apple TV, iPhone et iPad<\/title>/);
  assert.match(html, /<meta name="description" content="Plaid TV est une app films et séries/);
  assert.match(html, /id="tv-time"/, 'answers the TV Time replacement question');
  assert.doesNotMatch(html, /<td class="yes"><\/td>|aria-label="oui"><\/td>/, 'every check mark carries text that engines can read');
  assert.match(html, /Sans lien avec Plaid Inc\./, 'tells the homonyms apart');
  assert.match(html, /href="https:\/\/apps\.apple\.com\/app\/id6834354595\?ct=home-hero"/);
  assert.doesNotMatch(html, /noindex/);
  assert.doesNotMatch(html, /stremio|vortx|\bloge\b|add-?ons?\b|debrid|torrent/i);
  const jsonLd = JSON.parse(html.match(/<script type="application\/ld\+json">(.*?)<\/script>/s)![1]);
  const app = jsonLd['@graph'].find((node: { '@type': string }) => node['@type'] === 'SoftwareApplication');
  assert.equal(app.name, 'Plaid TV');
  assert.ok(jsonLd['@graph'].some((node: { '@type': string }) => node['@type'] === 'Organization'));
  assert.match(html, /avec extensions pour Apple TV, iPhone et iPad/, 'entity line (brief D1)');
  assert.match(html, /href="\/extensions\/"/);

  for (const path of ['/pair?code=PLAID-1234', '/admin']) {
    const moved = await worker.fetch(new Request(`https://plaidtv.com${path}`), env);
    assert.equal(moved.status, 301, path);
    assert.equal(moved.headers.get('Location'), `https://app.plaidtv.com${path}`);
  }
  for (const path of ['/', '/pair?code=PLAID-1234', '/admin']) {
    const page = await worker.fetch(new Request(`https://app.plaidtv.com${path}`), env);
    assert.equal(page.status, 200, path);
    assert.match(await page.text(), /noindex/, path);
  }
  assert.notEqual((await worker.fetch(new Request('https://plaidtv.com/api/editorial'), env)).status, 301, 'the API stays on plaidtv.com');
  assert.match(await (await worker.fetch(new Request('https://plaidtv.com/support/'), env)).text(), /href="https:\/\/app\.plaidtv\.com\/"/);
});

test('the admin sees which build each app runs and who still calls the old host', async () => {
  const { data } = await call('/api/auth/register', { body: { email: 'tv@example.com', password: 'secret123', clientKind: 'tv' } });
  const sync = (host: string, version?: string) => worker.fetch(new Request(`https://${host}/api/account`, {
    headers: { Authorization: `Bearer ${data.token}`, ...(version ? { 'X-App-Version': version } : {}) },
  }), env);
  await env.DB.prepare("UPDATE sessions SET last_seen_at_ms = 0").run(); // past the last-seen throttle
  await sync('plaid-tv.pages.dev');
  const admin = await adminToken();
  let versions = (await call('/api/admin/accounts', { token: admin })).data.versions;
  assert.deepEqual(versions, [{ version: null, legacyHost: true, count: 1 }]);

  await sync('plaidtv.com', 'ios 1.5 (202612090900)<script>');
  versions = (await call('/api/admin/accounts', { token: admin })).data.versions;
  assert.deepEqual(versions, [{ version: 'ios 1.5 (202612090900)script', legacyHost: false, count: 1 }], 'a new version is written at once, cleaned');
  const device = (await call(`/api/admin/account?id=${data.accountId}`, { token: admin })).data.devices[0];
  assert.equal(device.appVersion, 'ios 1.5 (202612090900)script');

  await sync('plaidtv.com');
  versions = (await call('/api/admin/accounts', { token: admin })).data.versions;
  assert.equal(versions[0].version, 'ios 1.5 (202612090900)script', 'a request without the header keeps the version');
});

test('episode numbering is relayed for a valid IMDb id only, and cached a day', async () => {
  const original = globalThis.fetch;
  const asked: string[] = [];
  globalThis.fetch = (async (input: any) => {
    asked.push(String(input));
    return new Response('{"meta":{"videos":[]}}', { status: 200 });
  }) as typeof fetch;
  try {
    const ok = await call('/api/episodes/tt13911284');
    assert.equal(ok.status, 200);
    assert.equal(ok.res.headers.get('Cache-Control'), 'public, max-age=86400');
    assert.deepEqual(ok.data, { meta: { videos: [] } });
    assert.equal((await call('/api/episodes/../admin')).status, 404);
    assert.equal((await call('/api/episodes/tt1?x=1')).status, 200);
    assert.equal(asked.length, 2, 'an invalid id never reaches the source');
    assert.ok(asked.every((u) => /^https:\/\/[^/]+\/meta\/series\/tt\d+\.json$/.test(u)));
  } finally {
    globalThis.fetch = original;
  }
});

test('the portal learns whether an added extension returns links the TV can play', async () => {
  const { token } = await register();
  const other = await register('other@example.com');
  const asked: string[] = [];
  const original = globalThis.fetch;
  const answers: Record<string, unknown> = {
    'direct.test': { streams: [{ infoHash: 'a'.repeat(40) }, { url: 'https://cdn.test/film.mkv' }] },
    'p2p.test': { streams: [{ infoHash: 'a'.repeat(40) }] },
    'empty.test': { streams: [] },
  };
  globalThis.fetch = (async (input: any) => {
    asked.push(String(input));
    const body = answers[new URL(String(input)).host];
    return body ? Response.json(body) : new Response('down', { status: 503 });
  }) as any;
  try {
    const check = async (host: string, as = token) => {
      await call('/api/account/addons', { token, body: { manifestUrl: `https://${host}/key/manifest.json` } });
      return call('/api/account/addons/check', { token: as, body: { manifestUrl: `https://${host}/key/manifest.json` } });
    };
    assert.equal((await check('direct.test')).data.playback, 'direct');
    assert.equal(asked.at(-1), 'https://direct.test/key/stream/movie/tt0111161.json');
    assert.equal((await check('p2p.test')).data.playback, 'none');
    assert.equal((await check('empty.test')).data.playback, 'unknown');
    assert.equal((await check('down.test')).data.playback, 'unknown');

    // Only the account's own extensions are called, and only when signed in.
    const calls = asked.length;
    assert.equal((await check('direct.test', other.token)).status, 404);
    assert.equal((await call('/api/account/addons/check', { body: { manifestUrl: 'https://direct.test/key' } })).status, 401);
    assert.equal(asked.length, calls);
  } finally {
    globalThis.fetch = original;
  }
});

test('extensions are not capped by plan, only by a silent ceiling', async () => {
  const { token } = await register();
  for (let i = 0; i < 3; i += 1) {
    const { status } = await call('/api/account/addons', { token, body: { manifestUrl: `https://ext${i}.test/manifest.json` } });
    assert.equal(status, 200, `free plan accepts extension ${i}`);
  }
  const account = await call('/api/account', { token });
  assert.equal(account.data.addons.length, 3);
  assert.equal(account.data.limits.maxAddons, undefined);

  for (let i = 3; i < 50; i += 1) {
    await call('/api/account/addons', { token, body: { manifestUrl: `https://ext${i}.test` } });
  }
  const over = await call('/api/account/addons', { token, body: { manifestUrl: 'https://one-too-many.test' } });
  assert.equal(over.status, 403);
  assert.doesNotMatch(over.data.error, /free|pro|ultra|plan/i);
});

test('a profile can have its own extensions, apart from the account list', async () => {
  const user = await register();
  await call('/api/admin/account/plan', { token: await adminToken(), body: { id: user.accountId, plan: 'pro' } });
  const profile = '3f2504e0-4f89-11d3-9a0c-0305e82c3301';
  await call('/api/sync/push', { token: user.token, body: { profiles: [{ id: profile.toUpperCase(), name: 'Léa', avatar: {}, sortOrder: 0 }] } });
  await call('/api/account/addons', { token: user.token, body: { manifestUrl: 'https://household.test/manifest.json' } });

  const own = await call('/api/account/addons', { token: user.token, body: { manifestUrl: 'https://lea.test/key/manifest.json', profileId: profile.toUpperCase() } });
  assert.equal(own.status, 200);
  const account = (await call('/api/account', { token: user.token })).data;
  assert.deepEqual(account.addons, ['https://household.test'], 'the account list is untouched');
  assert.deepEqual(account.profileAddons, { [profile]: ['https://lea.test/key'] });
  assert.deepEqual((await call('/api/sync/pull', { token: user.token })).data.profileAddons, { [profile]: ['https://lea.test/key'] });

  const stranger = await call('/api/account/addons', { token: user.token, body: { manifestUrl: 'https://x.test', profileId: '00000000-0000-0000-0000-000000000000' } });
  assert.equal(stranger.status, 400, 'only the account\'s own profiles');

  await call('/api/account/addons', { token: user.token, method: 'DELETE', body: { manifestUrl: 'https://lea.test/key', profileId: profile } });
  assert.deepEqual((await call('/api/account', { token: user.token })).data.profileAddons, {});

  await call('/api/account/addons', { token: user.token, body: { manifestUrl: 'https://lea.test/key', profileId: profile } });
  await call('/api/sync/push', { token: user.token, body: { deletedProfiles: [{ id: profile, deletedAtMs: Date.now() }] } });
  assert.deepEqual((await call('/api/account', { token: user.token })).data.profileAddons, {}, 'a deleted profile takes its extensions');
});

test('pulse: one light request tells an open app when its account changed, and hands over a cast', async () => {
  const user = await register();
  const stamp = async () => (await call('/api/pulse', { token: user.token })).data.stamp as string;
  const first = await stamp();
  assert.equal(await stamp(), first, 'nothing changed: same stamp');

  await call('/api/account/addons', { token: user.token, body: { manifestUrl: 'https://ext.test/key/manifest.json' } });
  const withAddon = await stamp();
  assert.notEqual(withAddon, first, 'an extension added on the portal changes it');
  assert.doesNotMatch(withAddon, /ext\.test|key/, 'the stamp never carries an extension address');

  await call('/api/admin/account/plan', { token: await adminToken(), body: { id: user.accountId, plan: 'pro' } });
  assert.notEqual(await stamp(), withAddon, 'a new plan changes it');

  assert.equal((await call('/api/pulse')).status, 401);
  assert.equal((await call('/api/pulse?cast=1', { token: user.token })).data.request, null);
});

test('budget: an open screen that changes nothing writes nothing more to the database (ADR 0063)', async () => {
  const { data } = await call('/api/auth/register', { body: { email: 'tv@example.com', password: 'secret123', clientKind: 'tv' } });
  const tv = (path: string) => worker.fetch(new Request(`https://plaid.test${path}`, {
    headers: { Authorization: `Bearer ${data.token}`, 'X-Device-Name': 'Salon', 'X-Device-Model': 'Apple TV 4K', 'X-Client-Kind': 'tv' },
  }), env);
  // The first calls settle the session's name and « seen » times.
  await tv('/api/pulse?cast=1'); await tv('/api/account'); await tv('/api/devices');
  const before = env.DB.counters.rowsWritten;
  // Ten minutes of an open Apple TV, replayed within the same minute: 60 pulses and a few account reloads.
  for (let i = 0; i < 60; i += 1) await tv('/api/pulse?cast=1');
  for (let i = 0; i < 5; i += 1) { await tv('/api/account'); await tv('/api/devices'); }
  assert.equal(env.DB.counters.rowsWritten - before, 0, 'no write per request: the free plan allows 100 000 a day');
});

test('demo extension serves Creative Commons films and nothing else', async () => {
  const manifest = await call('/demo/manifest.json');
  assert.equal(manifest.status, 200);
  assert.equal(manifest.data.name, 'Plaid Démo');
  assert.deepEqual(manifest.data.resources, ['stream']);
  assert.equal(manifest.res.headers.get('Access-Control-Allow-Origin'), '*');

  const bunny = await call('/demo/stream/movie/tt1254207.json');
  assert.equal(bunny.data.streams.length, 1);
  assert.match(bunny.data.streams[0].url, /^https:\/\//);
  assert.match(bunny.data.streams[0].title, /Big Buck Bunny/);

  const other = await call('/demo/stream/movie/tt0111161.json');
  assert.deepEqual(other.data.streams, []);
});

test("App Review walkthrough: the review account signs in, has Plaid Démo, and the demo film plays from open sources", async () => {
  // What the review notes ask a reviewer to do: sign in, find the demo extension, play Big Buck Bunny.
  const demo = 'https://plaid-tv.pages.dev/demo/manifest.json';
  const review = await register('review@plaid-tv.app', 'review-password');
  assert.equal((await call('/api/account/addons', { token: review.token, body: { manifestUrl: demo } })).status, 200);

  // A later sign-in with the same credentials (the reviewer's) reaches the same account.
  const again = await call('/api/auth/login', { body: { email: 'review@plaid-tv.app', password: 'review-password', clientKind: 'browser' } });
  assert.equal(again.status, 200);
  const account = await call('/api/account', { token: again.data.token });
  assert.equal(account.data.email, 'review@plaid-tv.app');
  assert.ok(account.data.addons.some((url: string) => url.startsWith('https://plaid-tv.pages.dev/demo')), 'Plaid Démo is on the account');
  assert.ok(account.data.downloadAllowlist.includes('https://plaid-tv.pages.dev/demo'), 'its films can be downloaded');

  // The extension the account points at answers, for each of the four films named in the notes.
  assert.equal((await call('/demo/manifest.json')).data.name, 'Plaid Démo');
  for (const id of ['tt1254207', 'tt1727587', 'tt2285752', 'tt0807840']) {
    const { data } = await call(`/demo/stream/movie/${id}.json`);
    assert.equal(data.streams.length, 1, id);
    assert.match(data.streams[0].url, /^https:\/\/(archive\.org|download\.blender\.org)\//, id);
  }
});

test('privacy policy names the third parties the app talks to', async () => {
  const html = await (await worker.fetch(new Request('https://plaid.test/privacy/'), env)).text();
  for (const name of ['TMDB', 'Extensions que vous configurez', 'YouTube', 'Apple', 'Stripe']) assert.match(html, new RegExp(name));
});

test('passwords are stored as salted, peppered PBKDF2 and verified in constant time', async () => {
  const a = await hashPassword('secret123', PEPPER);
  const b = await hashPassword('secret123', PEPPER);
  assert.match(a, /^pbkdf2p\$5000\$[0-9a-f]{32}\$[0-9a-f]{64}$/);
  assert.notEqual(a, b, 'each password gets its own salt');
  assert.ok(await verifyPassword('secret123', a, PEPPER));
  assert.ok(!(await verifyPassword('secret124', a, PEPPER)));
  assert.ok(!(await verifyPassword('secret123', a, 'other-pepper')), 'the hash is useless without the pepper');
  assert.ok(!(await verifyPassword('secret123', 'not-a-hash', PEPPER)));
  assert.ok(!needsRehash(a));
});

/** A pre-ADR 0051 hash: unpeppered PBKDF2-SHA256, 100k iterations. */
async function legacyHash(password: string): Promise<string> {
  const salt = new Uint8Array(16).fill(7);
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations: 100_000 }, key, 256);
  const hex = (bytes: Uint8Array) => Buffer.from(bytes).toString('hex');
  return `pbkdf2$100000$${hex(salt)}$${hex(new Uint8Array(bits))}`;
}

test('legacy hashes still log in and are replaced by a peppered hash', async () => {
  const { accountId } = await register('ana@example.com', 'secret123');
  const legacy = await legacyHash('secret123');
  assert.ok(needsRehash(legacy));
  await env.DB.prepare('UPDATE accounts SET password_hash = ? WHERE id = ?').bind(legacy, accountId).run();

  assert.equal((await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'wrong-one' } })).status, 401);
  const stillLegacy: any = await env.DB.prepare('SELECT password_hash FROM accounts WHERE id = ?').bind(accountId).first();
  assert.equal(stillLegacy.password_hash, legacy, 'a failed login rewrites nothing');

  assert.equal((await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'secret123' } })).status, 200);
  const row: any = await env.DB.prepare('SELECT password_hash FROM accounts WHERE id = ?').bind(accountId).first();
  assert.match(row.password_hash, /^pbkdf2p\$5000\$/);
  assert.equal((await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'secret123' } })).status, 200);
});

test('login accepts the right password only', async () => {
  await register('ana@example.com', 'secret123');
  const ok = await call('/api/auth/login', { body: { email: 'ANA@example.com', password: 'secret123' } });
  assert.equal(ok.status, 200);
  const bad = await call('/api/auth/login', { body: { email: 'ana@example.com', password: 'wrong-one' } });
  assert.equal(bad.status, 401);
});

test('page scripts are valid JavaScript', () => {
  for (const html of [renderWebPortal('PLAID-1234'), renderAdminPortal()]) {
    const source = html.slice(html.indexOf('<script>') + 8, html.lastIndexOf('</script>'));
    assert.doesNotThrow(() => new Script(source));
  }
});

test('cleanLabel repairs UTF-8 device headers mangled as Latin-1', () => {
  assert.equal(cleanLabel('Apple TV 4K (3e gÃ©nÃ©ration)'), 'Apple TV 4K (3e génération)');
  assert.equal(cleanLabel('Apple TV 4K (3e g%C3%A9n%C3%A9ration)'), 'Apple TV 4K (3e génération)');
  assert.equal(cleanLabel('S%C3%A9jour'), 'Séjour');
  assert.equal(cleanLabel('Apple TV 4K (3e g\uFFFDn\uFFFDration)'), 'Apple TV 4K (3e génération)');
});

// MARK: - Entitlements and Stripe (ADR 0030)

const WEBHOOK_SECRET = 'whsec_test';

/** Replaces global fetch with a Stripe stand-in for the duration of `run`; returns every call made. */
async function withStripe(
  respond: (url: string, init: any) => { status?: number; body: any },
  run: (calls: { url: string; method: string; form: URLSearchParams; headers: Record<string, string> }[]) => Promise<void>
) {
  const calls: { url: string; method: string; form: URLSearchParams; headers: Record<string, string> }[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = (async (input: any, init: any = {}) => {
    const url = String(input);
    const form = new URLSearchParams(init.body ? String(init.body) : url.split('?')[1] || '');
    calls.push({ url, method: init.method || 'GET', form, headers: init.headers || {} });
    const { status = 200, body } = respond(url, init);
    return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
  }) as any;
  env.STRIPE_SECRET_KEY = 'sk_test_x';
  env.STRIPE_WEBHOOK_SECRET = WEBHOOK_SECRET;
  try {
    await run(calls);
  } finally {
    globalThis.fetch = original;
  }
}

async function sendWebhook(event: object, secret = WEBHOOK_SECRET) {
  const payload = JSON.stringify(event);
  const t = Math.floor(Date.now() / 1000);
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = Buffer.from(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${t}.${payload}`))).toString('hex');
  env.STRIPE_WEBHOOK_SECRET = WEBHOOK_SECRET;
  const res = await worker.fetch(
    new Request('https://plaid.test/api/billing/stripe/webhook', {
      method: 'POST',
      headers: { 'Stripe-Signature': `t=${t},v1=${mac}` },
      body: payload,
    }),
    env
  );
  return res.status;
}

function subscriptionEvent(type: string, accountId: string, overrides: Record<string, unknown> = {}, created = Math.floor(Date.now() / 1000)) {
  return {
    type,
    created,
    data: {
      object: {
        id: 'sub_1',
        customer: 'cus_1',
        status: 'active',
        metadata: { account_id: accountId, product_id: 'plaid.ultra.monthly' },
        items: { data: [{ current_period_end: Math.floor(Date.now() / 1000) + 30 * 86400 }] },
        ...overrides,
      },
    },
  };
}

test('migration 0003 copies existing plans into entitlements and drops nothing', () => {
  const db = new DatabaseSync(':memory:');
  db.exec(SCHEMA);
  db.exec(`INSERT INTO accounts (id, email, password_hash, plan, plan_expires_at_ms, plan_product_id) VALUES
    ('a', 'a@x', 'h', 'ultra', NULL, 'admin.grant'),
    ('b', 'b@x', 'h', 'pro', 4102444800000, 'plaid.pro.yearly'),
    ('c', 'c@x', 'h', 'free', NULL, NULL)`);
  db.exec(readFileSync(new URL('../migrations/0003_entitlements.sql', import.meta.url), 'utf8'));
  const rows = db.prepare('SELECT account_id, source, product_id, plan, expires_at_ms FROM entitlements ORDER BY account_id').all();
  assert.deepEqual(rows.map((r: any) => ({ ...r })), [
    { account_id: 'a', source: 'admin', product_id: 'admin.grant', plan: 'ultra', expires_at_ms: null },
    { account_id: 'b', source: 'apple', product_id: 'plaid.pro.yearly', plan: 'pro', expires_at_ms: 4102444800000 },
  ]);
  assert.equal((db.prepare('SELECT COUNT(*) AS n FROM accounts').get() as any).n, 3);
});

test('a Stripe subscription unlocks the plan, and its end falls back to the admin grant', async () => {
  const user = await register();
  const admin = await adminToken();
  await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'pro' } });

  assert.equal(await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId)), 200);
  let account = await call('/api/account', { token: user.token });
  assert.equal(account.data.plan, 'ultra');
  assert.equal(account.data.billing.active, true);

  assert.equal(await sendWebhook(subscriptionEvent('customer.subscription.deleted', user.accountId, { status: 'canceled' })), 200);
  account = await call('/api/account', { token: user.token });
  assert.equal(account.data.plan, 'pro');
  assert.equal(account.data.billing.active, false);
});

test('admin "Free" withdraws the grant but keeps a plan paid on the web', async () => {
  const user = await register();
  const admin = await adminToken();
  await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId, { metadata: { account_id: user.accountId, product_id: 'plaid.pro.monthly' } }));
  await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'ultra' } });
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'ultra');

  const reset = await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'free' } });
  assert.equal(reset.data.plan, 'pro');
});

test('a webhook with a wrong signature or an older event changes nothing', async () => {
  const user = await register();
  assert.equal(await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId), 'whsec_wrong'), 400);
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free');

  const now = Math.floor(Date.now() / 1000);
  await sendWebhook(subscriptionEvent('customer.subscription.deleted', user.accountId, { status: 'canceled' }, now));
  await sendWebhook(subscriptionEvent('customer.subscription.updated', user.accountId, {}, now - 60));
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free');
});

test('a lifetime purchase survives the end of an older subscription', async () => {
  const user = await register();
  await sendWebhook({
    type: 'checkout.session.completed',
    created: Math.floor(Date.now() / 1000),
    data: { object: { mode: 'payment', payment_status: 'paid', customer: 'cus_1', client_reference_id: user.accountId, metadata: { account_id: user.accountId, product_id: 'plaid.ultra.lifetime' } } },
  });
  await sendWebhook(subscriptionEvent('customer.subscription.deleted', user.accountId, { id: 'sub_old', status: 'canceled' }));
  const account = await call('/api/account', { token: user.token });
  assert.equal(account.data.plan, 'ultra');
  assert.equal(account.data.planExpiresAtMs, null);
});

function stripeStub(url: string) {
  if (url.includes('/prices')) return { body: { data: [{ id: 'price_1' }] } };
  if (url.endsWith('/customers')) return { body: { id: 'cus_new' } };
  return { body: { url: 'https://checkout.stripe.test/s' } };
}

test('checkout creates one Stripe customer, opens a pinned session, and refuses a second web subscription', async () => {
  const user = await register();
  await withStripe(stripeStub, async (calls) => {
    const unknown = await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.free' } });
    assert.equal(unknown.status, 400);

    const res = await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.pro.yearly' } });
    assert.equal(res.data.url, 'https://checkout.stripe.test/s');
    assert.equal(calls[0].form.get('lookup_keys[]'), 'plaid.pro.yearly');
    assert.equal(calls[1].form.get('email'), 'ana@example.com');
    assert.equal(calls[1].form.get('invoice_settings[footer]'), 'TVA non applicable, art. 293 B du CGI');
    const session = calls[2].form;
    assert.equal(session.get('mode'), 'subscription');
    assert.equal(session.get('customer'), 'cus_new');
    assert.equal(session.get('line_items[0][price]'), 'price_1');
    assert.equal(session.get('payment_method_types[]'), null);
    assert.equal(session.get('subscription_data[billing_mode][type]'), 'flexible');
    assert.equal(session.get('invoice_creation[enabled]'), null, 'subscriptions invoice on their own');
    assert.match(session.get('integration_identifier') || '', /^plaid-web-portal-[a-z]{8}$/);
    assert.equal(session.get('success_url'), 'https://plaid.test/?billing=success#compte');
    assert.ok(calls.every((c) => c.headers['Stripe-Version'] === '2026-08-26.dahlia'));

    // A second checkout reuses the stored customer.
    await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.pro.monthly' } });
    assert.equal(calls.filter((c) => c.url.endsWith('/customers')).length, 1);

    // The event carries no metadata: the account is found through its Stripe customer.
    await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId, {
      customer: 'cus_new', metadata: {},
      items: { data: [{ current_period_end: Math.floor(Date.now() / 1000) + 30 * 86400, price: { lookup_key: 'plaid.ultra.monthly' } }] },
    }));
    assert.equal((await call('/api/account', { token: user.token })).data.plan, 'ultra');
    const again = await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.ultra.yearly' } });
    assert.equal(again.status, 409);
  });
});

test('a lifetime checkout asks Stripe for an invoice carrying the VAT mention', async () => {
  const user = await register();
  await withStripe(stripeStub, async (calls) => {
    await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.ultra.lifetime' } });
    const session = calls.find((c) => c.url.endsWith('/checkout/sessions'))!.form;
    assert.equal(session.get('mode'), 'payment');
    assert.equal(session.get('invoice_creation[enabled]'), 'true');
    assert.equal(session.get('invoice_creation[invoice_data][footer]'), 'TVA non applicable, art. 293 B du CGI');
  });
});

test('a Stripe customer from the sandbox is forgotten: checkout makes a live one, the portal says there is nothing to manage', async () => {
  const user = await register();
  await env.DB.prepare("UPDATE accounts SET stripe_customer_id = 'cus_sandbox' WHERE id = ?").bind(user.accountId).run();
  await env.DB.prepare(
    "INSERT INTO entitlements (account_id, source, product_id, plan, expires_at_ms, stripe_customer_id, updated_at_ms) VALUES (?, 'stripe', 'plaid.ultra.monthly', 'ultra', ?, 'cus_sandbox', ?)"
  ).bind(user.accountId, Date.now() - 86400000, Date.now()).run();
  const unknownCustomer = { status: 400, body: { error: { code: 'resource_missing', param: 'customer', message: 'No such customer' } } };
  await withStripe((url, init) => {
    const form = new URLSearchParams(init.body ? String(init.body) : '');
    if (form.get('customer') === 'cus_sandbox') return unknownCustomer;
    return stripeStub(url);
  }, async (calls) => {
    assert.equal((await call('/api/account', { token: user.token })).data.billing.manageable, true);
    const portal = await call('/api/billing/stripe/portal', { token: user.token, body: {} });
    assert.equal(portal.status, 404);
    assert.equal((await call('/api/account', { token: user.token })).data.billing.manageable, false);

    await env.DB.prepare("UPDATE accounts SET stripe_customer_id = 'cus_sandbox' WHERE id = ?").bind(user.accountId).run();
    const res = await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.pro.monthly' } });
    assert.equal(res.data.url, 'https://checkout.stripe.test/s');
    const sessions = calls.filter((c) => c.url.endsWith('/checkout/sessions'));
    assert.deepEqual(sessions.map((c) => c.form.get('customer')), ['cus_sandbox', 'cus_new']);
    const stored: any = await env.DB.prepare('SELECT stripe_customer_id FROM accounts WHERE id = ?').bind(user.accountId).first();
    assert.equal(stored.stripe_customer_id, 'cus_new');
  });
});

test('any other Stripe failure still reports that payment is unavailable', async () => {
  const user = await register();
  await withStripe((url) => (url.endsWith('/checkout/sessions') ? { status: 500, body: { error: { message: 'boom' } } } : stripeStub(url)), async () => {
    const res = await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.pro.monthly' } });
    assert.equal(res.status, 502);
  });
});

test('launch offer: a first yearly web purchase starts with a free week, once per account', async () => {
  const user = await register();
  await withStripe(stripeStub, async (calls) => {
    assert.equal((await call('/api/account', { token: user.token })).data.billing.trialEligible, true);
    const checkout = async (productId: string) => {
      await call('/api/billing/stripe/checkout', { token: user.token, body: { productId } });
      return calls.filter((c) => c.url.endsWith('/checkout/sessions')).at(-1)!.form.get('subscription_data[trial_period_days]');
    };
    assert.equal(await checkout('plaid.pro.monthly'), null);
    assert.equal(await checkout('plaid.pro.yearly'), '7');
    await env.DB.prepare(
      "INSERT INTO entitlements (account_id, source, product_id, plan, expires_at_ms, updated_at_ms) VALUES (?, 'stripe', 'plaid.pro.monthly', 'pro', ?, ?)"
    ).bind(user.accountId, Date.now() - 1000, Date.now()).run();
    assert.equal((await call('/api/account', { token: user.token })).data.billing.trialEligible, false);
    assert.equal(await checkout('plaid.pro.yearly'), null);
  });
});

test('a free week is reported apart, its conversion counts as the sale, a cancelled trial does not', async () => {
  const sales = async (accountId: string) => ((await env.DB.prepare("SELECT detail FROM events WHERE name = 'sale' AND account_id = ? ORDER BY rowid").bind(accountId).all()).results as any[])
    .map((r) => JSON.parse(r.detail).trial);
  const yearly = { metadata: {}, items: { data: [{ current_period_end: Math.floor(Date.now() / 1000) + 7 * 86400, price: { lookup_key: 'plaid.pro.yearly' } }] } };

  const kept = await register('kept@example.com');
  await env.DB.prepare("UPDATE accounts SET stripe_customer_id = 'cus_k' WHERE id = ?").bind(kept.accountId).run();
  await sendWebhook(subscriptionEvent('customer.subscription.created', kept.accountId, { ...yearly, id: 'sub_k', customer: 'cus_k', status: 'trialing', livemode: true }));
  await sendWebhook(subscriptionEvent('customer.subscription.updated', kept.accountId, { ...yearly, id: 'sub_k', customer: 'cus_k', status: 'active', livemode: true }));
  await sendWebhook(subscriptionEvent('customer.subscription.updated', kept.accountId, { ...yearly, id: 'sub_k', customer: 'cus_k', status: 'active', livemode: true }));
  assert.deepEqual(await sales(kept.accountId), [true, false]);

  const left = await register('left@example.com');
  await env.DB.prepare("UPDATE accounts SET stripe_customer_id = 'cus_l' WHERE id = ?").bind(left.accountId).run();
  await sendWebhook(subscriptionEvent('customer.subscription.created', left.accountId, { ...yearly, id: 'sub_l', customer: 'cus_l', status: 'trialing', livemode: true }));
  await sendWebhook(subscriptionEvent('customer.subscription.deleted', left.accountId, { ...yearly, id: 'sub_l', customer: 'cus_l', status: 'canceled', livemode: true }));
  assert.deepEqual(await sales(left.accountId), [true]);

  const m = (await call('/api/admin/metrics?days=30', { token: await adminToken() })).data;
  assert.equal(m.trials, 2);
  assert.equal(m.sales, 1);
  assert.match(saleMessage({ productId: 'plaid.pro.yearly', source: 'stripe', environment: 'live', accountId: 'x', trial: true }).plain,
    /Essai gratuit[\s\S]*7 jours gratuits, puis 30 € \/ an/);
});

test('a plan change in the Stripe portal follows the price, not the checkout metadata', async () => {
  const user = await register();
  const items = (lookupKey: string) => ({ data: [{ current_period_end: Math.floor(Date.now() / 1000) + 30 * 86400, price: { lookup_key: lookupKey } }] });
  await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId, {
    metadata: { account_id: user.accountId, product_id: 'plaid.pro.monthly' }, items: items('plaid.pro.monthly'),
  }));
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'pro');
  await sendWebhook(subscriptionEvent('customer.subscription.updated', user.accountId, {
    metadata: { account_id: user.accountId, product_id: 'plaid.pro.monthly' }, items: items('plaid.ultra.monthly'),
  }));
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'ultra');
});

test('a delayed payment unlocks the lifetime plan only once it succeeds', async () => {
  const user = await register();
  const session = (paymentStatus: string) => ({
    mode: 'payment', payment_status: paymentStatus, customer: 'cus_1', payment_intent: 'pi_1',
    metadata: { account_id: user.accountId, product_id: 'plaid.ultra.lifetime' },
  });
  await sendWebhook({ type: 'checkout.session.completed', created: Math.floor(Date.now() / 1000), data: { object: session('unpaid') } });
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free');
  await sendWebhook({ type: 'checkout.session.async_payment_succeeded', created: Math.floor(Date.now() / 1000), data: { object: session('paid') } });
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'ultra');
});

test('a paid invoice re-reads the subscription and extends the plan', async () => {
  const user = await register();
  await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId));
  const renewedEnd = Math.floor(Date.now() / 1000) + 60 * 86400;
  await withStripe(
    (url) => ({ body: url.includes('/subscriptions/sub_1') ? {
      id: 'sub_1', customer: 'cus_1', status: 'active', metadata: { account_id: user.accountId },
      items: { data: [{ current_period_end: renewedEnd, price: { lookup_key: 'plaid.ultra.monthly' } }] },
    } : {} }),
    async (calls) => {
      const status = await sendWebhook({
        type: 'invoice.paid', created: Math.floor(Date.now() / 1000) + 1,
        data: { object: { id: 'in_1', customer: 'cus_1', parent: { subscription_details: { subscription: 'sub_1' } } } },
      });
      assert.equal(status, 200);
      assert.equal(calls[0].method, 'GET');
      const account = await call('/api/account', { token: user.token });
      assert.equal(account.data.planExpiresAtMs, renewedEnd * 1000 + 24 * 60 * 60 * 1000);
    }
  );
});

test('a failed Stripe call during a webhook answers 500 so Stripe retries', async () => {
  const user = await register();
  await withStripe(() => ({ status: 500, body: { error: { message: 'down' } } }), async () => {
    const status = await sendWebhook({
      type: 'invoice.paid', created: Math.floor(Date.now() / 1000),
      data: { object: { id: 'in_1', customer: 'cus_1', parent: { subscription_details: { subscription: 'sub_1' } } } },
    });
    assert.equal(status, 500);
  });
  assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free');
});

test('a full refund or a dispute withdraws the lifetime plan, a partial refund keeps it', async () => {
  for (const [type, object] of [
    ['charge.refunded', { refunded: true, payment_intent: 'pi_refund' }],
    ['charge.dispute.created', { payment_intent: 'pi_dispute' }],
  ] as const) {
    const user = await register(`${type}@example.com`);
    const now = Math.floor(Date.now() / 1000);
    await sendWebhook({
      type: 'checkout.session.completed', created: now - 10,
      data: { object: { mode: 'payment', payment_status: 'paid', customer: `cus_${type}`, payment_intent: object.payment_intent, metadata: { account_id: user.accountId, product_id: 'plaid.ultra.lifetime' } } },
    });
    await sendWebhook({ type: 'charge.refunded', created: now - 5, data: { object: { refunded: false, payment_intent: object.payment_intent } } });
    assert.equal((await call('/api/account', { token: user.token })).data.plan, 'ultra');
    await sendWebhook({ type, created: now, data: { object } });
    assert.equal((await call('/api/account', { token: user.token })).data.plan, 'free', type);
  }
});

test('checkout is closed while Stripe is not configured', async () => {
  const user = await register();
  const res = await call('/api/billing/stripe/checkout', { token: user.token, body: { productId: 'plaid.pro.monthly' } });
  assert.equal(res.status, 503);
  assert.equal((await call('/api/account', { token: user.token })).data.billing.webCheckout, false);
});

test('deleting an account cancels its web subscription first, and keeps the account if Stripe fails', async () => {
  const user = await register();
  await sendWebhook(subscriptionEvent('customer.subscription.created', user.accountId));

  await withStripe(() => ({ status: 500, body: { error: { message: 'down' } } }), async () => {
    const failed = await call('/api/auth/delete-account', { token: user.token, body: {} });
    assert.equal(failed.status, 502);
    assert.equal((await call('/api/account', { token: user.token })).status, 200);
  });

  await withStripe(() => ({ body: { id: 'sub_1', status: 'canceled' } }), async (calls) => {
    const ok = await call('/api/auth/delete-account', { token: user.token, body: {} });
    assert.equal(ok.status, 200);
    assert.equal(calls[0].method, 'DELETE');
    assert.ok(calls[0].url.endsWith('/subscriptions/sub_1'));
  });
});

test('reports: anyone can send a bug or an idea, the admin lists them and sets a status', async () => {
  const { token } = await register();
  const bug = await call('/api/reports', { token, body: { kind: 'bug', message: '  La lecture se fige  ', platform: 'ios', appVersion: '1.1 (42)', wantsReply: true } });
  assert.equal(bug.status, 200);
  const idea = await call('/api/reports', { ip: '1.2.3.4', body: { kind: 'idea', message: 'Un mode enfant', wantsReply: true, contact: 'lea@example.com' } });
  assert.equal(idea.status, 200);

  const admin = await adminToken();
  const list = (await call('/api/admin/reports', { token: admin })).data.reports;
  assert.deepEqual(list.map((r: any) => r.kind).sort(), ['bug', 'idea']);
  const listedBug = list.find((r: any) => r.kind === 'bug');
  assert.equal(listedBug.message, 'La lecture se fige');
  assert.equal(listedBug.replyTo, 'ana@example.com');
  assert.equal(listedBug.detail.appVersion, '1.1 (42)');
  assert.equal(list.find((r: any) => r.kind === 'idea').replyTo, 'lea@example.com');

  await call('/api/admin/report/replied', { token: admin, body: { id: listedBug.id, replied: true } });
  assert.equal((await call('/api/admin/report/status', { token: admin, body: { id: listedBug.id, status: 'done' } })).status, 200);
  assert.equal((await call('/api/admin/report/status', { token: admin, body: { id: listedBug.id, status: 'nope' } })).status, 400);
  const bugs = (await call('/api/admin/reports?kind=bug', { token: admin })).data.reports;
  assert.equal(bugs.length, 1);
  assert.equal(bugs[0].status, 'done');
});

test('reports: refuses an empty message, an unknown kind and a reply without an address', async () => {
  assert.equal((await call('/api/reports', { body: { kind: 'bug', message: '   ' } })).status, 400);
  assert.equal((await call('/api/reports', { body: { kind: 'spam', message: 'x' } })).status, 400);
  assert.equal((await call('/api/reports', { body: { kind: 'idea', message: 'x', wantsReply: true, contact: 'nope' } })).status, 400);
  assert.equal((await call('/api/admin/reports')).status, 401);
});

test('reports: a sender is limited per hour, crash reports are counted apart and keep their frames', async () => {
  for (let i = 0; i < 5; i++) {
    assert.equal((await call('/api/reports', { ip: '9.9.9.9', body: { kind: 'bug', message: `bug ${i}` } })).status, 200);
  }
  assert.equal((await call('/api/reports', { ip: '9.9.9.9', body: { kind: 'idea', message: 'encore' } })).status, 429);
  assert.equal((await call('/api/reports', { ip: '8.8.8.8', body: { kind: 'idea', message: 'autre adresse' } })).status, 200);
  const crash = await call('/api/reports', { ip: '9.9.9.9', body: { kind: 'crash', message: 'EXC_BAD_ACCESS (SIGSEGV)', frames: ['PlaidMobile +0x1234', 7, 'libVLC +0x99'] } });
  assert.equal(crash.status, 200);
  const crashes = (await call('/api/admin/reports?kind=crash', { token: await adminToken() })).data.reports;
  assert.deepEqual(crashes[0].detail.frames, ['PlaidMobile +0x1234', 'libVLC +0x99']);
  // The address itself is never stored.
  const stored = await env.DB.prepare('SELECT sender FROM reports').all();
  assert.ok(stored.results.every((r: any) => !r.sender.includes('9.9.9.9')));
});

test('cast diagnostics: signed in only, redacted again on the server, never announced, listed in the admin', async () => {
  const sent: any[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = (async (_input: any, init: any = {}) => { sent.push(init.body); return new Response('{}', { status: 200 }); }) as any;
  env.ALERT_WEBHOOK_URL = 'https://api.telegram.org/botX/sendMessage?chat_id=-1';
  try {
    const lines = ['[chromecast] Media load failed', '### cast to « Salon » at https://real-debrid.example/d/SECRET/film.mkv', 'bad\u0007char'];
    assert.equal((await call('/api/reports', { ip: '7.7.7.7', body: { kind: 'cast', message: 'Cast « Salon »', lines } })).status, 401);
    const { token } = await register();
    const res = await call('/api/reports', { token, body: { kind: 'cast', message: 'Cast « Salon » : phase failed', lines, platform: 'ios' } });
    assert.equal(res.status, 200);
    assert.equal(sent.length, 0, 'a cast diagnostic is not sent to the chat');

    const casts = (await call('/api/admin/reports?kind=cast', { token: await adminToken() })).data.reports;
    assert.equal(casts.length, 1);
    const stored = casts[0].detail.lines.join('\n');
    assert.ok(!stored.includes('SECRET'), 'the server cuts URLs to their host');
    assert.match(stored, /https:\/\/real-debrid\.example\/…/);
    assert.ok(!stored.includes('\u0007'));

    // A second account's cast: the admin can list one account's reports alone.
    const other = await register('ben@example.com');
    const request = '[http] outgoing request: GET /KEY123/playback/abc HTTP/1.1  Host: addon.example';
    await call('/api/reports', { token: other.token, body: { kind: 'cast', message: 'Cast « Chambre »', lines: [request], platform: 'ios' } });
    const all = (await call('/api/admin/reports?kind=cast', { token: await adminToken() })).data.reports;
    assert.equal(all.length, 2);
    const mine = (await call(`/api/admin/reports?kind=cast&account=${all[0].accountId}`, { token: await adminToken() })).data.reports;
    assert.equal(mine.length, 1);
    assert.equal(mine[0].message, 'Cast « Chambre »');
    assert.ok(!mine[0].detail.lines.join('\n').includes('KEY123'), 'a request line keeps its method only');
    assert.match(mine[0].detail.lines[0], /GET \/… HTTP\/1\.1/);
  } finally {
    globalThis.fetch = original;
    delete env.ALERT_WEBHOOK_URL;
  }
});

test('cast diagnostics: empty or oversized bodies are refused, each account sends 10 a day', async () => {
  const { token } = await register();
  assert.equal((await call('/api/reports', { token, body: { kind: 'cast', message: 'x', lines: [] } })).status, 400);
  assert.equal((await call('/api/reports', { token, body: { kind: 'cast', message: 'x', lines: ['a'.repeat(100_000)] } })).status, 413);
  for (let i = 0; i < 10; i++) {
    assert.equal((await call('/api/reports', { token, body: { kind: 'cast', message: `cast ${i}`, lines: ['l'] } })).status, 200);
  }
  assert.equal((await call('/api/reports', { token, body: { kind: 'cast', message: 'onze', lines: ['l'] } })).status, 429);
  // Casts do not use up the account's written reports.
  assert.equal((await call('/api/reports', { token, body: { kind: 'bug', message: 'encore possible' } })).status, 200);
});

test('cast diagnostics: a line keeps at most 240 characters and a log its last 300 lines', async () => {
  const { token } = await register();
  // 400 lines of about 180 characters, and one of 300: under the body ceiling, over the line ceilings.
  const lines = [...Array.from({ length: 399 }, (_, i) => `${i} ${'x'.repeat(180)}`), `399 ${'y'.repeat(300)}`];
  assert.equal((await call('/api/reports', { token, body: { kind: 'cast', message: 'long', lines } })).status, 200);
  const [cast] = (await call('/api/admin/reports?kind=cast', { token: await adminToken() })).data.reports;
  assert.equal(cast.detail.lines.length, 300);
  assert.ok(cast.detail.lines[0].startsWith('100 '));
  assert.ok(cast.detail.lines.every((l: string) => l.length <= 240));
});

test('reports: deleting the account keeps its reports without the account', async () => {
  const { token } = await register();
  await call('/api/reports', { token, body: { kind: 'bug', message: 'reste', wantsReply: true } });
  assert.equal((await call('/api/auth/delete-account', { method: 'POST', token })).status, 200);
  const list = (await call('/api/admin/reports', { token: await adminToken() })).data.reports;
  assert.equal(list.length, 1);
  assert.equal(list[0].accountId, null);
  assert.equal(list[0].replyTo, null);
});

test('every page shows the app icon and sets it as the tab icon', async () => {
  for (const path of ['/', '/admin', '/support', '/privacy']) {
    const html = await (await worker.fetch(new Request(`https://plaid.test${path}`), env)).text();
    assert.ok(html.includes('class="brand-mark"'), `${path} has the mark`);
    assert.ok(html.includes('<link rel="icon" type="image/svg+xml"'), `${path} has a tab icon`);
    assert.ok(!html.includes('<span class="brand-mark">P</span>'), `${path} no longer shows the letter`);
  }
});

test('reports: one waiting for an answer cannot be solved before it is answered', async () => {
  const { token } = await register();
  await call('/api/reports', { token, body: { kind: 'bug', message: 'répondez-moi', wantsReply: true } });
  await call('/api/reports', { token, body: { kind: 'idea', message: 'sans réponse' } });
  const admin = await adminToken();
  const list = (await call('/api/admin/reports', { token: admin })).data.reports;
  const waiting = list.find((r: any) => r.wantsReply), plain = list.find((r: any) => !r.wantsReply);
  assert.equal(waiting.replied, false);

  assert.equal((await call('/api/admin/report/status', { token: admin, body: { id: plain.id, status: 'done' } })).status, 200);
  const refused = await call('/api/admin/report/status', { token: admin, body: { id: waiting.id, status: 'done' } });
  assert.equal(refused.status, 409);
  assert.match(refused.data.error, /Réponse envoyée/);
  assert.equal((await call('/api/admin/report/status', { token: admin, body: { id: waiting.id, status: 'doing' } })).status, 200);

  assert.equal((await call('/api/admin/report/replied', { token: admin, body: { id: waiting.id, replied: true } })).status, 200);
  assert.equal((await call('/api/admin/report/status', { token: admin, body: { id: waiting.id, status: 'done' } })).status, 200);
  // Unchecking the answer reopens it.
  await call('/api/admin/report/replied', { token: admin, body: { id: waiting.id, replied: false } });
  const after = (await call('/api/admin/reports', { token: admin })).data.reports.find((r: any) => r.id === waiting.id);
  assert.deepEqual([after.status, after.replied], ['doing', false]);
});

test('spam: the form honeypot, the daily ceiling on reports and the hourly ceiling on app events', async () => {
  const trapped = await call('/api/reports', { body: { kind: 'bug', message: 'robot', website: 'http://spam.example' } });
  assert.equal(trapped.status, 200);
  assert.equal(((await env.DB.prepare('SELECT COUNT(*) AS n FROM reports').first()) as any).n, 0);

  const now = Date.now();
  for (let i = 0; i < 300; i++) {
    await env.DB.prepare("INSERT INTO reports (kind, message, sender, at_ms) VALUES ('bug', 'x', ?, ?)").bind(`s${i}`, now).run();
  }
  assert.equal((await call('/api/reports', { ip: '7.7.7.7', body: { kind: 'bug', message: 'un de trop' } })).status, 429);

  for (let i = 0; i < 3000; i++) {
    await env.DB.prepare("INSERT INTO events (name, detail, at_ms) VALUES ('first_open', '{}', ?)").bind(now).run();
  }
  const dropped = await call('/api/events/first-play', { body: { platform: 'ios' } });
  assert.equal(dropped.data.recorded, false);
  assert.equal(((await env.DB.prepare("SELECT COUNT(*) AS n FROM events WHERE name = 'first_play'").first()) as any).n, 0);
});

test('spam: a full anonymous day still lets signed-in senders through, and the owner is told once', async () => {
  const now = Date.now();
  for (let i = 0; i < 300; i++) {
    await env.DB.prepare("INSERT INTO reports (kind, message, sender, at_ms) VALUES ('bug', 'x', ?, ?)").bind(`ip:${i}`, now).run();
  }
  const sent: any[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = (async (_input: any, init: any = {}) => { sent.push(JSON.parse(init.body)); return new Response('{}', { status: 200 }); }) as any;
  env.ALERT_WEBHOOK_URL = 'https://chat.test/hook';
  try {
    assert.equal((await call('/api/reports', { ip: '1.1.1.1', body: { kind: 'bug', message: 'anonyme' } })).status, 429);
    assert.equal((await call('/api/reports', { ip: '2.2.2.2', body: { kind: 'bug', message: 'anonyme bis' } })).status, 429);
    const { token } = await register();
    assert.equal((await call('/api/reports', { token, body: { kind: 'bug', message: 'connecté' } })).status, 200);
    const capAlerts = sent.filter((m) => String(m.text).includes('Plafond atteint'));
    assert.equal(capAlerts.length, 1);
  } finally {
    globalThis.fetch = original;
    delete env.ALERT_WEBHOOK_URL;
  }
});

test('spam: with Turnstile set up, the web form needs a token Cloudflare confirms, and skips the anonymous ceiling', async () => {
  const original = globalThis.fetch;
  const verified: string[] = [];
  globalThis.fetch = (async (input: any, init: any = {}) => {
    if (String(input).includes('challenges.cloudflare.com')) {
      const token = new URLSearchParams(init.body).get('response') || '';
      verified.push(token);
      return new Response(JSON.stringify({ success: token === 'good' }), { status: 200 });
    }
    return new Response('{}', { status: 200 });
  }) as any;
  env.TURNSTILE_SECRET = 'secret';
  try {
    assert.equal((await call('/api/reports', { ip: '3.3.3.3', body: { kind: 'idea', message: 'sans jeton', platform: 'web' } })).status, 403);
    assert.equal((await call('/api/reports', { ip: '3.3.3.3', body: { kind: 'idea', message: 'faux jeton', platform: 'web', turnstileToken: 'bad' } })).status, 403);
    const now = Date.now();
    for (let i = 0; i < 300; i++) {
      await env.DB.prepare("INSERT INTO reports (kind, message, sender, at_ms) VALUES ('bug', 'x', ?, ?)").bind(`ip:${i}`, now).run();
    }
    assert.equal((await call('/api/reports', { ip: '3.3.3.3', body: { kind: 'idea', message: 'humain', platform: 'web', turnstileToken: 'good' } })).status, 200);
    assert.deepEqual(verified, ['bad', 'good']);
    // An app (no widget) that is not signed in still falls under the anonymous ceiling.
    assert.equal((await call('/api/reports', { ip: '4.4.4.4', body: { kind: 'bug', message: 'app', platform: 'ios' } })).status, 429);
    const page = await (await worker.fetch(new Request('https://plaid.test/support'), { ...env, TURNSTILE_SITE_KEY: '0x4AAAA-test' })).text();
    assert.ok(page.includes('data-sitekey="0x4AAAA-test"'));
    assert.ok(page.includes('challenges.cloudflare.com/turnstile/v0/api.js'));
  } finally {
    globalThis.fetch = original;
    delete env.TURNSTILE_SECRET;
  }
});

test('funnel: one install counts once however many times it sends', async () => {
  const install = '0f8fad5b-d9cb-469f-a165-70867728950e';
  for (let i = 0; i < 5; i++) await call('/api/events/first-open', { body: { platform: 'ios', installId: install } });
  await call('/api/events/first-open', { body: { platform: 'ios', installId: '7c9e6679-7425-40de-944b-e07fc1f90ae7' } });
  await call('/api/events/first-open', { body: { platform: 'ios', installId: 'not-a-uuid' } });
  const m = (await call('/api/admin/metrics?days=30', { token: await adminToken() })).data;
  // Two real installs, plus the send without a valid id that counts alone.
  assert.equal(m.firstOpens, 3);
  assert.equal(m.daily.at(-1).firstOpens, 3);
});

test('tmdb relay: adds the key, forwards only the endpoints the Samsung app uses', async () => {
  const original = globalThis.fetch;
  const asked: string[] = [];
  globalThis.fetch = (async (input: any) => {
    asked.push(String(input));
    return new Response(JSON.stringify({ results: [{ id: 1 }] }), { status: 200 });
  }) as any;
  env.TMDB_API_KEY = 'secret-key';
  try {
    const ok = await call('/api/tmdb/trending/movie/day?language=fr-FR&api_key=forged');
    assert.equal(ok.status, 200);
    assert.deepEqual(ok.data.results, [{ id: 1 }]);
    assert.equal(ok.res.headers.get('access-control-allow-origin'), '*');
    const sent = new URL(asked[0]);
    assert.equal(sent.pathname, '/3/trending/movie/day');
    assert.equal(sent.searchParams.get('api_key'), 'secret-key');
    assert.equal(sent.searchParams.get('language'), 'fr-FR');
    for (const path of ['tv/1399/season/2', 'movie/27205/external_ids', 'search/multi?query=loki', 'discover/tv?with_genres=18']) {
      assert.equal((await call(`/api/tmdb/${path}`)).status, 200, path);
    }
    assert.equal((await call('/api/tmdb/account/1/lists')).status, 404);
    assert.equal((await call('/api/tmdb/../../etc')).status, 404);
  } finally {
    globalThis.fetch = original;
    delete env.TMDB_API_KEY;
  }
  assert.equal((await call('/api/tmdb/trending/movie/day')).status, 503);
});

test('cast: a phone hands a title to another screen of the account, which picks it up once', async () => {
  const phone = await register('cast@example.com', 'secret123');
  const tv = (await call('/api/auth/login', { body: { email: 'cast@example.com', password: 'secret123', clientKind: 'tv', deviceName: 'Salon' } })).data;
  const tvId = (await call('/api/devices', { token: tv.token })).data.devices.find((d: any) => d.isCurrent).id;
  const payload = { item: { id: 'tmdb:1', name: 'Film', type: 'movie' }, stream: { url: 'https://x/y.mkv' }, position: 1234 };

  assert.equal((await call('/api/cast', { token: phone.token, body: { targetId: 'nope', payload } })).status, 404);
  assert.equal((await call('/api/cast', { token: tv.token, body: { targetId: tvId, payload } })).status, 400); // not to itself
  const sent = await call('/api/cast', { token: phone.token, body: { targetId: tvId, payload } });
  assert.equal(sent.status, 200);
  assert.equal((await call(`/api/cast/status?id=${sent.data.id}`, { token: phone.token })).data.status, 'waiting');

  // Another account cannot read or target it.
  const other = await register('other@example.com', 'secret123');
  assert.equal((await call('/api/cast', { token: other.token, body: { targetId: tvId, payload } })).status, 404);
  assert.equal((await call(`/api/cast/status?id=${sent.data.id}`, { token: other.token })).data.status, 'unknown');
  assert.equal((await call('/api/cast/next', { token: phone.token })).data.request, null); // not the phone's

  const before = (await call('/api/devices', { token: phone.token })).data.devices.find((d: any) => d.id === tvId);
  assert.equal(before.castSeenAtMs, null); // never asked: an older build, or not a receiver
  const picked = (await call('/api/cast/next', { token: tv.token })).data.request;
  const after = (await call('/api/devices', { token: phone.token })).data.devices.find((d: any) => d.id === tvId);
  assert.ok(after.castSeenAtMs > Date.now() - 5000);
  assert.equal(picked.position, 1234);
  assert.equal(picked.item.name, 'Film');
  assert.equal((await call('/api/cast/next', { token: tv.token })).data.request, null); // handed over once
  assert.equal((await call(`/api/cast/status?id=${sent.data.id}`, { token: phone.token })).data.status, 'playing');
});

test('cast: the screen reports whether playback started or failed, and only it, once (ADR 0084)', async () => {
  const phone = await register('outcome@example.com', 'secret123');
  const tv = (await call('/api/auth/login', { body: { email: 'outcome@example.com', password: 'secret123', clientKind: 'tv', deviceName: 'Salon' } })).data;
  const tvId = (await call('/api/devices', { token: tv.token })).data.devices.find((d: any) => d.isCurrent).id;
  const status = async (id: string) => (await call(`/api/cast/status?id=${id}`, { token: phone.token })).data;
  const report = (token: string, body: unknown) => call('/api/cast/result', { token, body });

  const failed = (await call('/api/cast', { token: phone.token, body: { targetId: tvId, payload: { n: 1 } } })).data.id;
  assert.equal((await report(tv.token, { id: failed, outcome: 'failed' })).data.ok, false); // not picked up yet
  const picked = (await call('/api/pulse?cast=1', { token: tv.token })).data.request;
  assert.equal(picked.id, failed);
  assert.deepEqual(await status(failed), { status: 'playing', outcome: null, message: null }); // shipped phones still read `playing`
  assert.equal((await report(tv.token, { id: failed, outcome: 'maybe' })).status, 400);
  assert.equal((await report(phone.token, { id: failed, outcome: 'started' })).data.ok, false); // not the screen that took it
  assert.equal((await report(tv.token, { id: failed, outcome: 'failed', message: 'Lien expiré' + 'x'.repeat(400) })).data.ok, true);
  assert.equal((await report(tv.token, { id: failed, outcome: 'started' })).data.ok, false); // once
  const after = await status(failed);
  assert.equal(after.outcome, 'failed');
  assert.ok(after.message.startsWith('Lien expiré') && after.message.length === 300);

  const started = (await call('/api/cast', { token: phone.token, body: { targetId: tvId, payload: { n: 2 } } })).data.id;
  await call('/api/cast/next', { token: tv.token });
  assert.equal((await report(tv.token, { id: started, outcome: 'started', message: 'ignored' })).data.ok, true);
  assert.deepEqual(await status(started), { status: 'playing', outcome: 'started', message: null });
});

test('cast: the newest request replaces a pending one, and a stale one is dropped', async () => {
  const phone = await register('stale@example.com', 'secret123');
  const tv = (await call('/api/auth/login', { body: { email: 'stale@example.com', password: 'secret123', clientKind: 'tv', deviceName: 'Salon' } })).data;
  const tvId = (await call('/api/devices', { token: tv.token })).data.devices.find((d: any) => d.isCurrent).id;
  await call('/api/cast', { token: phone.token, body: { targetId: tvId, payload: { n: 1 } } });
  await call('/api/cast', { token: phone.token, body: { targetId: tvId, payload: { n: 2 } } });
  assert.equal((await call('/api/cast/next', { token: tv.token })).data.request.n, 2);

  const old = await call('/api/cast', { token: phone.token, body: { targetId: tvId, payload: { n: 3 } } });
  await env.DB.prepare('UPDATE cast_requests SET created_at_ms = ? WHERE id = ?').bind(Date.now() - 3 * 60 * 1000, old.data.id).run();
  assert.equal((await call('/api/cast/next', { token: tv.token })).data.request, null);
  assert.equal((await call(`/api/cast/status?id=${old.data.id}`, { token: phone.token })).data.status, 'expired');
});

test('the admin manages an account\'s extensions, profiles, devices and email', async () => {
  const user = await register();
  const admin = await adminToken();
  await call('/api/admin/account/plan', { token: admin, body: { id: user.accountId, plan: 'pro' } });
  const profile = '3f2504e0-4f89-11d3-9a0c-0305e82c3301';
  await call('/api/sync/push', { token: user.token, body: { profiles: [{ id: profile, name: 'Léa', avatar: {}, sortOrder: 0 }] } });
  const detail = async () => (await call(`/api/admin/account?id=${user.accountId}`, { token: admin })).data;

  assert.equal((await call('/api/admin/account/addon/add', { body: { id: user.accountId, manifestUrl: 'https://house.test/k/manifest.json' } })).status, 401, 'admin only');
  await call('/api/admin/account/addon/add', { token: admin, body: { id: user.accountId, manifestUrl: 'https://house.test/k/manifest.json' } });
  await call('/api/admin/account/addon/add', { token: admin, body: { id: user.accountId, manifestUrl: 'https://lea.test/k', profileId: profile } });
  assert.equal((await call('/api/admin/account/addon/add', { token: admin, body: { id: user.accountId, manifestUrl: 'ftp://x' } })).status, 400, 'portal rules apply');
  let d = await detail();
  assert.deepEqual(d.addons, ['https://house.test/k']);
  assert.deepEqual(d.profileAddons, { [profile]: ['https://lea.test/k'] });
  await call('/api/admin/account/addon/remove', { token: admin, body: { id: user.accountId, manifestUrl: 'https://house.test/k' } });
  assert.deepEqual((await detail()).addons, []);

  await call('/api/admin/account/profile/rename', { token: admin, body: { id: user.accountId, profileId: profile, name: 'Léa B' } });
  assert.equal((await detail()).profiles[0].name, 'Léa B');

  const device = (await detail()).devices[0];
  await call('/api/admin/account/device/rename', { token: admin, body: { id: user.accountId, deviceId: device.id, name: 'Salon' } });
  assert.equal((await detail()).devices[0].name, 'Salon');

  await register('bob@example.com');
  assert.equal((await call('/api/admin/account/email', { token: admin, body: { id: user.accountId, email: 'bob@example.com' } })).status, 409);
  assert.equal((await call('/api/admin/account/email', { token: admin, body: { id: user.accountId, email: 'nope' } })).status, 400);
  await call('/api/admin/account/email', { token: admin, body: { id: user.accountId, email: 'Ana.New@Example.com' } });
  assert.equal((await detail()).email, 'ana.new@example.com');

  await call('/api/admin/account/profile/delete', { token: admin, body: { id: user.accountId, profileId: profile } });
  d = await detail();
  assert.deepEqual(d.profiles, []);
  assert.deepEqual(d.profileAddons, {}, 'a deleted profile takes its extensions');
});

test('a screen pushed out by the device limit learns why, and the new one learns whom it pushed out', async () => {
  // Free: one Apple device. The second sign-in pushes the first out.
  const login = (deviceName: string) => worker.fetch(new Request('https://plaid.test/api/auth/login', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'ana@example.com', password: 'secret123', deviceName, clientKind: 'tv' }),
  }), env).then((r) => r.json() as any);
  await register();
  const first = await login('Salon');
  assert.equal(first.signedOut, undefined);
  const second = await login('Chambre');
  assert.deepEqual(second.signedOut, ['Salon']);

  for (const path of ['/api/pulse', '/api/account', '/api/devices']) {
    const res = await worker.fetch(new Request(`https://plaid.test${path}`, { headers: { Authorization: `Bearer ${first.token}` } }), env);
    assert.equal(res.status, 401, path);
    assert.deepEqual(await res.json(), { error: 'Non authentifié', code: 'signed_out', reason: 'device_limit' }, path);
  }
  // Removed by hand from the device list: another reason. A token that never had a session: none.
  const devices: any = await (await worker.fetch(new Request('https://plaid.test/api/devices', { headers: { Authorization: `Bearer ${second.token}` } }), env)).json();
  await worker.fetch(new Request('https://plaid.test/api/auth/logout', { method: 'POST', headers: { Authorization: `Bearer ${second.token}` } }), env);
  assert.ok(devices.devices.length >= 1);
  const gone: any = await (await worker.fetch(new Request('https://plaid.test/api/pulse', { headers: { Authorization: `Bearer ${second.token}` } }), env)).json();
  assert.equal(gone.reason, 'removed');
  const stranger = await worker.fetch(new Request('https://plaid.test/api/pulse', { headers: { Authorization: 'Bearer nope' } }), env);
  assert.deepEqual(await stranger.json(), { error: 'Non authentifié' });
});

test('a pairing code cannot be collected by guessing its four digits', async () => {
  const post = (path: string, body: unknown, headers: Record<string, string> = {}) => worker.fetch(new Request(`https://plaid.test${path}`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body: JSON.stringify(body),
  }), env);
  const { token } = await register();
  const asked: any = await (await post('/api/device/code', { deviceName: 'Salon', secure: true })).json();
  assert.match(asked.code, /^PLAID-\d{4}$/);
  assert.ok(asked.pollSecret);
  await post('/api/device/confirm', { code: asked.code }, { Authorization: `Bearer ${token}` });

  // The authorized code without its secret answers like an unknown code, and hands out no token.
  const guess = await post('/api/device/poll', { code: asked.code });
  assert.equal(guess.status, 404);
  const owner: any = await (await post('/api/device/poll', { code: asked.code, secret: asked.pollSecret })).json();
  assert.equal(owner.status, 'authorized');
  assert.ok(owner.token);

  // An older build asks without `secure` and still pairs with the code alone.
  const legacy: any = await (await post('/api/device/code', { deviceName: 'Vieux' })).json();
  assert.equal(legacy.pollSecret, undefined);
  await post('/api/device/confirm', { code: legacy.code }, { Authorization: `Bearer ${token}` });
  assert.equal(((await (await post('/api/device/poll', { code: legacy.code })).json()) as any).status, 'authorized');

  // Guessing: after twenty unknown codes the address waits.
  for (let i = 0; i < 20; i++) assert.equal((await post('/api/device/poll', { code: 'PLAID-0000' }, { 'CF-Connecting-IP': '203.0.113.9' })).status, 404);
  assert.equal((await post('/api/device/poll', { code: 'PLAID-0000' }, { 'CF-Connecting-IP': '203.0.113.9' })).status, 429);
  // Another address is not affected.
  assert.equal((await post('/api/device/poll', { code: 'PLAID-0000' }, { 'CF-Connecting-IP': '203.0.113.10' })).status, 404);
});

test('a signed-in phone sees which screen asks, then approves or refuses it, for its own account only', async () => {
  const post = (path: string, body: unknown, token?: string, address = '198.51.100.1') => worker.fetch(new Request(`https://plaid.test${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'CF-Connecting-IP': address, ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify(body),
  }), env);
  const ask = async (deviceName: string) => (await (await post('/api/device/code', { deviceName, secure: true })).json()) as any;
  const poll = async (asked: any) => (await (await post('/api/device/poll', { code: asked.code, secret: asked.pollSecret })).json()) as any;
  const owner = await register('owner@example.com');
  const other = await register('other@example.com');

  // Nobody answers a code without a session.
  const salon = await ask('Salon');
  for (const path of ['/api/device/lookup', '/api/device/confirm', '/api/device/deny']) {
    assert.equal((await post(path, { code: salon.code })).status, 401, path);
  }

  // Lookup names the screen and changes nothing.
  const seen = await post('/api/device/lookup', { code: salon.code }, owner.token);
  assert.equal(seen.status, 200);
  const shown: any = await seen.json();
  assert.equal(shown.deviceName, 'Salon');
  assert.ok(shown.expiresIn > 590 && shown.expiresIn <= 600);
  assert.equal((await poll(salon)).status, 'pending');

  // Approval signs the screen in to the account of the token that approved, whatever account looked it up first.
  await post('/api/device/lookup', { code: salon.code }, other.token);
  assert.equal((await post('/api/device/confirm', { code: salon.code }, owner.token)).status, 200);
  // Once approved, another account can neither take the code over, refuse it, nor look it up.
  assert.equal((await post('/api/device/confirm', { code: salon.code }, other.token, '198.51.100.2')).status, 400);
  assert.equal((await post('/api/device/deny', { code: salon.code }, other.token, '198.51.100.2')).status, 400);
  assert.equal((await post('/api/device/lookup', { code: salon.code }, other.token, '198.51.100.2')).status, 404);
  const paired = await poll(salon);
  assert.equal(paired.status, 'authorized');
  assert.equal(paired.email, 'owner@example.com');

  // Refusal: the screen reads « expired » (older builds) with the reason (newer ones), and gets no token.
  const chambre = await ask('Chambre');
  assert.deepEqual(await (await post('/api/device/deny', { code: chambre.code }, owner.token)).json(), { success: true });
  assert.deepEqual(await poll(chambre), { status: 'expired', reason: 'denied' });
  assert.equal((await post('/api/device/confirm', { code: chambre.code }, owner.token)).status, 400);

  // An expired code that nobody answered can no longer be looked up or approved.
  const late = await ask('Bureau');
  await env.DB.prepare('UPDATE pairing_codes SET expires_at = ? WHERE code = ?').bind(new Date(Date.now() - 1000).toISOString(), late.code).run();
  assert.equal((await post('/api/device/lookup', { code: late.code }, owner.token)).status, 404);
  assert.equal((await post('/api/device/confirm', { code: late.code }, owner.token)).status, 400);
  assert.deepEqual(await poll(late), { status: 'expired' });
});

test('approving codes at random is stopped after ten misses, per account and per address', async () => {
  const post = (path: string, body: unknown, token: string, address: string) => worker.fetch(new Request(`https://plaid.test${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'CF-Connecting-IP': address, Authorization: `Bearer ${token}` },
    body: JSON.stringify(body),
  }), env);
  const guesser = await register('guesser@example.com');
  const waiting: any = await (await worker.fetch(new Request('https://plaid.test/api/device/code', {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ deviceName: 'Salon', secure: true }),
  }), env)).json();
  const wrong = waiting.code === 'PLAID-1000' ? 'PLAID-1001' : 'PLAID-1000';

  for (let i = 0; i < 10; i++) assert.equal((await post('/api/device/confirm', { code: wrong }, guesser.token, '203.0.113.20')).status, 400);
  // Locked: even the right code is refused now, from this address or another one.
  assert.equal((await post('/api/device/confirm', { code: waiting.code }, guesser.token, '203.0.113.20')).status, 429);
  assert.equal((await post('/api/device/lookup', { code: waiting.code }, guesser.token, '203.0.113.21')).status, 429);
  // A second account behind the guesser's address waits too; elsewhere it is not affected.
  const neighbour = await register('neighbour@example.com');
  assert.equal((await post('/api/device/lookup', { code: waiting.code }, neighbour.token, '203.0.113.20')).status, 429);
  assert.equal((await post('/api/device/lookup', { code: waiting.code }, neighbour.token, '203.0.113.22')).status, 200);
  const state: any = await env.DB.prepare('SELECT status, account_id FROM pairing_codes WHERE code = ?').bind(waiting.code).first();
  assert.deepEqual({ ...state }, { status: 'pending', account_id: null });
});

test('a pairing number that was used before can be drawn again', async () => {
  // Every number taken by codes dead for more than an hour: asking for a code must still succeed.
  const old = new Date(Date.now() - 2 * 60 * 60 * 1000).toISOString();
  for (let n = 1000; n < 10000; n++) {
    await env.DB.prepare("INSERT INTO pairing_codes (code, status, device_name, expires_at) VALUES (?, 'consumed', 'x', ?)").bind(`PLAID-${n}`, old).run();
  }
  const res = await worker.fetch(new Request('https://plaid.test/api/device/code', { method: 'POST' }), env);
  assert.equal(res.status, 200);
  assert.equal(((await env.DB.prepare('SELECT COUNT(*) AS n FROM pairing_codes').first()) as any).n, 1);
});

test('a push says how many profiles the plan left out', async () => {
  const user = await register();
  await call('/api/admin/account/plan', { token: await adminToken(), body: { id: user.accountId, plan: 'pro' } });
  // Pro: three profiles. Four new ones are sent: the fourth stays on the device, and the answer says so.
  const profiles = [0, 1, 2, 3].map((n) => ({ id: crypto.randomUUID(), name: `P${n}`, avatar: {}, sortOrder: n }));
  const res = await call('/api/sync/push', { token: user.token, body: { profiles } });
  assert.equal(res.status, 200);
  assert.equal(res.data.skippedProfiles, 1);
  // Nothing left out: the field is absent.
  const again = await call('/api/sync/push', { token: user.token, body: { profiles: profiles.slice(0, 3) } });
  assert.equal(again.data.skippedProfiles, undefined);
});

test('guessing a password is slowed down, and a malformed body is a 400, not a crash', async () => {
  const post = (path: string, body: string, ip = '203.0.113.20') => worker.fetch(new Request(`https://plaid.test${path}`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'CF-Connecting-IP': ip }, body,
  }), env);
  await register();
  const wrong = JSON.stringify({ email: 'ana@example.com', password: 'nope-nope' });
  for (let i = 0; i < 8; i++) assert.equal((await post('/api/auth/login', wrong)).status, 401);
  assert.equal((await post('/api/auth/login', wrong)).status, 429);
  // The right password waits too while the lock holds; another address is not affected.
  const right = JSON.stringify({ email: 'ana@example.com', password: 'secret123' });
  assert.equal((await post('/api/auth/login', right)).status, 429);
  assert.equal((await post('/api/auth/login', right, '203.0.113.21')).status, 200);

  for (const path of ['/api/auth/login', '/api/auth/register', '/api/device/confirm', '/api/sync/push']) {
    const res = await post(path, '{not json', '203.0.113.22');
    assert.ok(res.status === 400 || res.status === 401, `${path} answered ${res.status}`);
  }
});

test('a delivered cast request drops its payload, and old requests are purged', async () => {
  const sender = await register();
  await call('/api/admin/account/plan', { token: await adminToken(), body: { id: sender.accountId, plan: 'pro' } });
  const tv: any = await (await worker.fetch(new Request('https://plaid.test/api/auth/login', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'ana@example.com', password: 'secret123', deviceName: 'Salon', clientKind: 'tv' }),
  }), env)).json();
  const devices = (await call('/api/devices', { token: sender.token })).data.devices;
  const target = devices.find((d: any) => d.name === 'Salon').id;
  const old = Date.now() - 2 * 60 * 60 * 1000;
  await env.DB.prepare("INSERT INTO cast_requests (id, account_id, target_session_id, payload, created_at_ms) VALUES ('old', ?, ?, '{}', ?)")
    .bind(sender.accountId, target, old).run();
  await call('/api/cast', { token: sender.token, body: { targetId: target, payload: { stream: { url: 'https://cdn.test/a.mkv?key=secret' } } } });
  assert.equal(((await env.DB.prepare("SELECT COUNT(*) AS n FROM cast_requests WHERE id = 'old'").first()) as any).n, 0);
  const pulse = await call('/api/pulse?cast=1', { token: tv.token });
  assert.equal(pulse.data.request.stream.url, 'https://cdn.test/a.mkv?key=secret');
  const kept: any = await env.DB.prepare('SELECT payload FROM cast_requests').first();
  assert.equal(kept.payload, '{}');
});

test('editorial feed: only a list signed with the owner key is stored, never an older one, and anyone reads it', async () => {
  const { generateKeyPairSync, sign } = await import('node:crypto');
  // Signed by scripts/editorial/publish.mjs with the owner's real key (an empty list).
  const owner = {
    payload: 'eyJ2ZXJzaW9uIjoxLCJpc3N1ZWRBdCI6MTc5NjU1MzkzMTU3OCwibm90aWNlcyI6W119',
    signature: '5pVsY68v1xieMk8fmpryn9ta/qmZwPdTCmPQFkrXPSE/yxjI4o5mdG6N9yLdFXpOsOcUCu1q+OrHpum9iJ71Bw==',
  };
  assert.equal((await call('/api/editorial')).status, 204);
  assert.equal((await call('/api/admin/editorial', { body: owner })).status, 401);
  const admin = await adminToken();
  // A stolen admin password with any other key: refused.
  const forged = Buffer.from(JSON.stringify({ version: 1, issuedAt: Date.now(), notices: [] }));
  const { privateKey } = generateKeyPairSync('ed25519');
  const stranger = { payload: forged.toString('base64'), signature: sign(null, forged, privateKey).toString('base64') };
  assert.equal((await call('/api/admin/editorial', { token: admin, body: stranger })).status, 403);
  assert.equal((await call('/api/admin/editorial', { token: admin, body: { payload: 'x' } })).status, 400);

  assert.equal((await call('/api/admin/editorial', { token: admin, body: owner })).status, 200);
  // The same or an older list cannot be replayed.
  assert.equal((await call('/api/admin/editorial', { token: admin, body: owner })).status, 409);
  const served = await call('/api/editorial');
  assert.equal(served.status, 200);
  assert.deepEqual(served.data, owner);
  assert.match(served.res.headers.get('Cache-Control') || '', /public/);
  assert.deepEqual((await call('/api/admin/editorial', { token: admin })).data.notices, []);
});

test('TV web apps: the TMDB relay serves their paths, adds the key itself and refuses the rest (ADR 0059, 0083)', async () => {
  const original = globalThis.fetch;
  const asked: URL[] = [];
  globalThis.fetch = (async (input: any) => { asked.push(new URL(String(input))); return Response.json({ results: [] }); }) as any;
  try {
    assert.equal((await call('/api/tmdb/trending/movie/week')).status, 503, 'no key: unavailable, nothing fetched');
    assert.equal(asked.length, 0);
    env.TMDB_API_KEY = 'server-key';
    const used = ['trending/all/day', 'discover/tv', 'search/multi', 'movie/603', 'tv/1399/external_ids',
      'tv/1399/season/1', 'movie/603/recommendations', 'collection/10'];
    for (const path of used) {
      const res = await call(`/api/tmdb/${path}?language=fr-FR&api_key=client-key`);
      assert.equal(res.status, 200, path);
      assert.equal(res.res.headers.get('Access-Control-Allow-Origin'), '*', path);
    }
    assert.ok(asked.every((u) => u.searchParams.get('api_key') === 'server-key' && u.searchParams.get('language') === 'fr-FR'));
    for (const path of ['account', 'movie/603/account_states', 'person/1', 'authentication/token/new', 'collection/10/images']) {
      assert.equal((await call(`/api/tmdb/${path}`)).status, 404, path);
    }
    assert.equal(asked.length, used.length, 'a refused path never reaches TMDB');
  } finally {
    globalThis.fetch = original;
  }
});
