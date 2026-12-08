/**
 * Admin API (`/api/admin/*`): one operator, authenticated by the `ADMIN_PASSWORD` Worker secret.
 * The admin is not an account row: its token carries `role: 'admin'` and no session, and the
 * account API rejects any token that has a role.
 */

import { json, sha256, hashPassword, signToken, readToken, parsePlan, effectivePlan, limitsFor, inferSessionKind, cleanLabel, MIN_PASSWORD_LENGTH, normalizeProfileId, LEGACY_HOST } from './shared.ts';
import type { Env } from './shared.ts';
import { setEntitlement, removeEntitlement, recomputePlan, isActive, ADMIN_PRODUCT_ID } from './entitlements.ts';
import { cancelStripeSubscription } from './stripe.ts';
import { alertOwner, saleMessage } from './alerts.ts';
import { handleDownloadAllowlist } from './downloads.ts';
import { handleEditorialAdmin } from './editorial.ts';
import { metrics } from './metrics.ts';
import { listReports, setReportStatus, setReportReplied } from './reports.ts';
import { addAddon, removeAddon, profileAddons, deleteProfileEverywhere } from './account-data.ts';

const ADMIN_TOKEN_TTL_S = 8 * 60 * 60;
const ACCOUNT_LIST_LIMIT = 200;
const LOGIN_MAX_FAILS = 5;
const LOGIN_LOCK_MS = 15 * 60 * 1000;
const RECENT_REVOKE_MS = 7 * 24 * 60 * 60 * 1000;

/** Isolate-local gate. Survives successive requests on a warm Worker; resets on cold start. */
const loginGate = new Map<string, { fails: number; lockedUntilMs: number }>();

/** Test hook: worker tests share one isolate and must not leak lockouts across cases. */
export function resetAdminLoginGate(): void {
  loginGate.clear();
}

export function clientKey(request: Request): string {
  return (
    request.headers.get('CF-Connecting-IP') ||
    request.headers.get('X-Forwarded-For')?.split(',')[0]?.trim() ||
    'unknown'
  );
}

function loginLocked(key: string, now = Date.now()): number {
  const row = loginGate.get(key);
  if (!row || row.lockedUntilMs <= now) return 0;
  return row.lockedUntilMs - now;
}

function noteLoginFailure(key: string, now = Date.now()): number {
  const row = loginGate.get(key) || { fails: 0, lockedUntilMs: 0 };
  row.fails += 1;
  if (row.fails >= LOGIN_MAX_FAILS) {
    row.lockedUntilMs = now + LOGIN_LOCK_MS;
    row.fails = 0;
  }
  loginGate.set(key, row);
  return Math.max(0, row.lockedUntilMs - now);
}

function clearLoginFailures(key: string): void {
  loginGate.delete(key);
}

/** Compares digests so the response time does not reveal how much of the password matched. */
async function passwordMatches(candidate: string, expected: string): Promise<boolean> {
  const [a, b] = await Promise.all([sha256(candidate), sha256(expected)]);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function isAdmin(request: Request, env: Env): Promise<boolean> {
  const token = (request.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  const payload = await readToken(token, env.JWT_SECRET);
  return payload?.role === 'admin';
}

/** One structured line per admin write, kept by Workers Logs. */
function audit(action: string, accountId: string, detail: Record<string, unknown> = {}): void {
  console.log(JSON.stringify({ audit: 'admin', action, accountId, ...detail, atMs: Date.now() }));
}

/** What the admin shows for a session: the app or browser, on which kind of screen. */
export type DeviceType = 'appletv' | 'iphone' | 'ipad' | 'phone-browser' | 'tablet-browser' | 'browser';

export function deviceType(kind: string, model: string | null): DeviceType {
  const m = (model || '').toLowerCase();
  const tablet = m.includes('ipad');
  const phone = m.includes('iphone') || m.includes('android');
  // The iPhone and iPad app open "tv" sessions (one session kind per app for now).
  if (kind === 'tv') return tablet ? 'ipad' : phone ? 'iphone' : 'appletv';
  return tablet ? 'tablet-browser' : phone ? 'phone-browser' : 'browser';
}

function mapDevice(d: any, revoked = false) {
  const name = cleanLabel(d.display_name || d.device_name, 'Appareil');
  const model = d.device_model ? cleanLabel(d.device_model, '') || null : null;
  return {
    id: d.id,
    name,
    model,
    kind: inferSessionKind(d.device_kind, name, model),
    type: deviceType(inferSessionKind(d.device_kind, name, model), model),
    createdAtMs: d.created_at_ms,
    lastSeenAtMs: d.last_seen_at_ms,
    appVersion: d.app_version ?? null,
    legacyHost: d.api_host === LEGACY_HOST,
    ...(revoked ? { revokedAtMs: d.revoked_at_ms } : {}),
  };
}

async function login(request: Request, env: Env): Promise<Response> {
  const key = clientKey(request);
  const remaining = loginLocked(key);
  if (remaining > 0) {
    const retryAfter = Math.ceil(remaining / 1000);
    audit('login_locked', '-', { retryAfterS: retryAfter });
    return json(
      { error: `Trop de tentatives. Réessayez dans ${Math.ceil(retryAfter / 60)} min.`, retryAfterS: retryAfter },
      429
    );
  }

  const { password } = (await request.json().catch(() => ({}))) as any;
  if (typeof password !== 'string' || !(await passwordMatches(password, env.ADMIN_PASSWORD!))) {
    const lockMs = noteLoginFailure(key);
    console.log(JSON.stringify({ audit: 'admin', action: 'login_failed', atMs: Date.now() }));
    if (lockMs > 0) {
      const retryAfter = Math.ceil(lockMs / 1000);
      return json(
        { error: `Trop de tentatives. Réessayez dans ${Math.ceil(retryAfter / 60)} min.`, retryAfterS: retryAfter },
        429
      );
    }
    return json({ error: 'Mot de passe administrateur incorrect.' }, 401);
  }
  clearLoginFailures(key);
  const now = Math.floor(Date.now() / 1000);
  const exp = now + ADMIN_TOKEN_TTL_S;
  audit('login', '-');
  return json({ token: await signToken({ sub: 'admin', role: 'admin', iat: now, exp }, env.JWT_SECRET), expiresAtMs: exp * 1000 });
}

async function listAccounts(env: Env, query: string): Promise<Response> {
  const now = Date.now();
  const q = query.trim().toLowerCase();
  const like = `%${q}%`;
  const rows = await env.DB.prepare(
    `SELECT a.id, a.email, a.nickname, a.plan, a.plan_expires_at_ms, a.created_at,
       (SELECT COUNT(DISTINCT lower(p.id)) FROM profiles p WHERE p.account_id = a.id) AS profiles,
       (SELECT COUNT(*) FROM sessions s WHERE s.account_id = a.id AND s.revoked_at_ms IS NULL) AS devices,
       (SELECT COUNT(*) FROM addons d WHERE d.account_id = a.id) AS addons,
       (SELECT MAX(s.last_seen_at_ms) FROM sessions s WHERE s.account_id = a.id) AS last_seen_at_ms
     FROM accounts a
     WHERE ? = '' OR a.email LIKE ? OR lower(IFNULL(a.nickname, '')) LIKE ?
     ORDER BY a.created_at DESC
     LIMIT ${ACCOUNT_LIST_LIMIT}`
  ).bind(q, like, like).all();

  const active = '(plan_expires_at_ms IS NULL OR plan_expires_at_ms <= 0 OR plan_expires_at_ms >= ?)';
  const totals: any = await env.DB.prepare(
    `SELECT COUNT(*) AS total,
       SUM(CASE WHEN plan = 'pro' AND ${active} THEN 1 ELSE 0 END) AS pro,
       SUM(CASE WHEN plan = 'ultra' AND ${active} THEN 1 ELSE 0 END) AS ultra,
       (SELECT COUNT(*) FROM sessions WHERE revoked_at_ms IS NULL) AS devices
     FROM accounts`
  ).bind(now, now).first();
  // App builds seen in the last 30 days (ADR 0078): which version runs, and who still calls the old host.
  const versions = await env.DB.prepare(
    `SELECT app_version, api_host = ? AS legacy_host, COUNT(*) AS count FROM sessions
     WHERE revoked_at_ms IS NULL AND device_kind = 'tv' AND last_seen_at_ms > ?
     GROUP BY app_version, legacy_host ORDER BY count DESC`
  ).bind(LEGACY_HOST, now - 30 * 24 * 3600 * 1000).all();
  const total = Number(totals?.total ?? 0);
  const pro = Number(totals?.pro ?? 0);
  const ultra = Number(totals?.ultra ?? 0);

  return json({
    totals: { accounts: total, free: total - pro - ultra, pro, ultra, devices: Number(totals?.devices ?? 0) },
    versions: (versions.results as any[]).map((v) => ({ version: v.app_version ?? null, legacyHost: v.legacy_host === 1, count: Number(v.count) })),
    accounts: (rows.results as any[]).map((r) => ({
      id: r.id,
      email: r.email,
      nickname: r.nickname || '',
      plan: effectivePlan(r.plan, r.plan_expires_at_ms, now),
      planExpiresAtMs: r.plan_expires_at_ms ?? null,
      createdAt: r.created_at,
      lastSeenAtMs: r.last_seen_at_ms ?? null,
      profiles: Number(r.profiles),
      devices: Number(r.devices),
      addons: Number(r.addons),
    })),
  });
}

async function findAccount(env: Env, id: unknown): Promise<any | null> {
  if (typeof id !== 'string' || !id) return null;
  return env.DB.prepare(
    'SELECT id, email, nickname, plan, plan_expires_at_ms, plan_product_id, created_at FROM accounts WHERE id = ?'
  ).bind(id).first();
}

async function accountDetail(env: Env, id: string | null): Promise<Response> {
  const account = await findAccount(env, id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  const since = Date.now() - RECENT_REVOKE_MS;
  const [profiles, devices, revoked, addons, sources, byProfile] = await Promise.all([
    env.DB.prepare(
      'SELECT lower(id) AS id, MAX(name) AS name, MAX(avatar_json) AS avatar_json FROM profiles WHERE account_id = ? GROUP BY lower(id) ORDER BY MIN(sort_order)'
    ).bind(account.id).all(),
    env.DB.prepare(
      `SELECT id, device_name, display_name, device_model, device_kind, created_at_ms, last_seen_at_ms, app_version, api_host
       FROM sessions WHERE account_id = ? AND revoked_at_ms IS NULL ORDER BY last_seen_at_ms DESC`
    ).bind(account.id).all(),
    env.DB.prepare(
      `SELECT id, device_name, display_name, device_model, device_kind, created_at_ms, last_seen_at_ms, revoked_at_ms
       FROM sessions WHERE account_id = ? AND revoked_at_ms IS NOT NULL AND revoked_at_ms > ?
       ORDER BY revoked_at_ms DESC LIMIT 5`
    ).bind(account.id, since).all(),
    env.DB.prepare('SELECT manifest_url FROM addons WHERE account_id = ? ORDER BY installed_at ASC').bind(account.id).all(),
    // Every purchase source: the plan is the best active one, so a grant below a paid plan changes nothing.
    env.DB.prepare('SELECT source, product_id, plan, expires_at_ms FROM entitlements WHERE account_id = ? ORDER BY updated_at_ms DESC')
      .bind(account.id).all(),
    profileAddons(env, account.id),
  ]);
  const plan = effectivePlan(account.plan, account.plan_expires_at_ms);
  const limits = limitsFor(plan);
  const activeDevices = (devices.results as any[]).map((d) => mapDevice(d));
  const tvCount = activeDevices.filter((d) => d.kind === 'tv').length;
  const browserCount = activeDevices.filter((d) => d.kind === 'browser').length;
  return json({
    id: account.id,
    email: account.email,
    nickname: account.nickname || '',
    plan,
    planExpiresAtMs: account.plan_expires_at_ms ?? null,
    planSource: account.plan_product_id || null,
    limits,
    usage: {
      profiles: (profiles.results as any[]).length,
      addons: (addons.results as any[]).length,
      tv: tvCount,
      browser: browserCount,
    },
    createdAt: account.created_at,
    profiles: profiles.results,
    devices: activeDevices,
    recentlyRevoked: (revoked.results as any[]).map((d) => mapDevice(d, true)),
    addons: (addons.results as any[]).map((a) => a.manifest_url),
    profileAddons: byProfile,
    sources: (sources.results as any[]).map((s) => ({
      source: s.source, productId: s.product_id, plan: s.plan, expiresAtMs: s.expires_at_ms ?? null, active: isActive(s.expires_at_ms),
    })),
  });
}

async function revokeSessions(env: Env, accountId: string): Promise<number> {
  const res = await env.DB.prepare(
    'UPDATE sessions SET revoked_at_ms = ? WHERE account_id = ? AND revoked_at_ms IS NULL'
  ).bind(Date.now(), accountId).run();
  return res.meta.changes;
}

async function setPlan(env: Env, body: any): Promise<Response> {
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  const granted = parsePlan(body.plan);
  const grantExpiresAtMs = granted !== 'free' && typeof body.expiresAtMs === 'number' && body.expiresAtMs > Date.now() ? body.expiresAtMs : null;
  // The grant is one source among others: "Free" withdraws the grant, never a plan the household paid for.
  if (granted === 'free') {
    await removeEntitlement(env, account.id, 'admin');
  } else {
    await setEntitlement(env, account.id, { source: 'admin', productId: ADMIN_PRODUCT_ID, plan: granted, expiresAtMs: grantExpiresAtMs });
  }
  const { plan, expiresAtMs, source } = await recomputePlan(env, account.id);
  audit('set_plan', account.id, { from: account.plan, to: plan, granted, expiresAtMs: grantExpiresAtMs });
  // `source` tells the admin when a purchase outranks the grant, so the plan shown is not the one chosen.
  return json({ success: true, plan, planExpiresAtMs: expiresAtMs, planSource: source });
}

async function resetPassword(env: Env, body: any): Promise<Response> {
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  if (typeof body.newPassword !== 'string' || body.newPassword.length < MIN_PASSWORD_LENGTH) {
    return json({ error: `Le mot de passe doit comporter au moins ${MIN_PASSWORD_LENGTH} caractères.` }, 400);
  }
  await env.DB.prepare('UPDATE accounts SET password_hash = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?')
    .bind(await hashPassword(body.newPassword, env.PASSWORD_PEPPER), account.id).run();
  // Whoever knew the old password may still hold a session: a reset signs everyone out.
  const revoked = await revokeSessions(env, account.id);
  audit('reset_password', account.id, { revokedSessions: revoked });
  return json({ success: true, revoked });
}

async function signOutEverywhere(env: Env, body: any): Promise<Response> {
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  const revoked = await revokeSessions(env, account.id);
  audit('sign_out_all', account.id, { revokedSessions: revoked });
  return json({ success: true, revoked });
}

async function revokeDevice(env: Env, body: any): Promise<Response> {
  const res = await env.DB.prepare(
    'UPDATE sessions SET revoked_at_ms = ? WHERE id = ? AND account_id = ? AND revoked_at_ms IS NULL'
  ).bind(Date.now(), String(body.deviceId || ''), String(body.id || '')).run();
  if (res.meta.changes === 0) return json({ error: 'Appareil introuvable.' }, 404);
  audit('revoke_device', String(body.id), { deviceId: body.deviceId });
  return json({ success: true });
}

async function deleteAccount(env: Env, body: any): Promise<Response> {
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  if (!(await cancelStripeSubscription(env, account.id))) {
    return json({ error: 'L’abonnement Stripe n’a pas pu être résilié : compte conservé.' }, 502);
  }
  await env.DB.prepare('DELETE FROM accounts WHERE id = ?').bind(account.id).run();
  audit('delete_account', account.id, { email: account.email });
  return json({ success: true });
}

/**
 * Removes one purchase source from an account, then recomputes its plan. A web subscription that is still billing
 * is refused: removing the row would leave the customer paying for nothing, so it is cancelled in Stripe instead.
 * An Apple purchase comes back with its next renewal; in the sandbox that is daily, until it stops by itself.
 */
async function removeSource(env: Env, body: any): Promise<Response> {
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  const source = body.source;
  if (source !== 'apple' && source !== 'stripe' && source !== 'admin') return json({ error: 'Source inconnue.' }, 400);
  const row: any = await env.DB.prepare('SELECT expires_at_ms, stripe_subscription_id FROM entitlements WHERE account_id = ? AND source = ?')
    .bind(account.id, source).first();
  if (!row) return json({ error: 'Cette source n’existe plus.' }, 404);
  if (source === 'stripe' && row.stripe_subscription_id && isActive(row.expires_at_ms)) {
    return json({ error: 'Abonnement web encore actif : annulez-le dans Stripe, la formule suivra.' }, 409);
  }
  await removeEntitlement(env, account.id, source);
  const { plan, expiresAtMs, source: winner } = await recomputePlan(env, account.id);
  audit('remove_source', account.id, { source, from: account.plan, to: plan });
  return json({ success: true, plan, planExpiresAtMs: expiresAtMs, planSource: winner });
}

/** Sends a sample receipt to the sale-alert chat, so its format can be checked without a purchase. */
async function sendSampleAlert(env: Env): Promise<Response> {
  if (!env.ALERT_WEBHOOK_URL) return json({ error: 'Aucune alerte configurée (ALERT_WEBHOOK_URL).' }, 409);
  const sent = await alertOwner(env, saleMessage({ productId: 'plaid.ultra.monthly', source: 'stripe', environment: 'live', accountId: '00000000-exemple', sample: true }));
  return sent ? json({ success: true }) : json({ error: 'Le service de discussion n’a pas accepté le message.' }, 502);
}

/** Extensions of the household or of one profile, with the portal's own rules (`account-data.ts`). */
async function changeAddon(env: Env, body: any, add: boolean): Promise<Response> {
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  const change = await (add ? addAddon : removeAddon)(env, account.id, body.manifestUrl, body.profileId);
  if (!change.ok) return json({ error: change.error }, change.status);
  // The URL often holds the viewer's provider key: the audit line keeps only its host.
  audit(add ? 'add_addon' : 'remove_addon', account.id, { host: hostOf(change.manifestUrl), profileId: change.profileId });
  return json({ success: true });
}

function hostOf(url: string): string {
  try { return new URL(url).host; } catch { return '?'; }
}

async function renameProfile(env: Env, body: any): Promise<Response> {
  const pid = normalizeProfileId(body.profileId);
  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 40) : '';
  if (!pid || !name) return json({ error: 'Profil et nom requis.' }, 400);
  const res = await env.DB.prepare('UPDATE profiles SET name = ?, updated_at = CURRENT_TIMESTAMP WHERE account_id = ? AND lower(id) = ?')
    .bind(name, String(body.id || ''), pid).run();
  if (res.meta.changes === 0) return json({ error: 'Profil introuvable.' }, 404);
  audit('rename_profile', String(body.id), { profileId: pid });
  return json({ success: true });
}

async function deleteProfile(env: Env, body: any): Promise<Response> {
  const pid = normalizeProfileId(body.profileId);
  const account = await findAccount(env, body.id);
  if (!account || !pid) return json({ error: 'Profil introuvable.' }, 404);
  const row = await env.DB.prepare('SELECT 1 FROM profiles WHERE account_id = ? AND lower(id) = ?').bind(account.id, pid).first();
  if (!row) return json({ error: 'Profil introuvable.' }, 404);
  await deleteProfileEverywhere(env, account.id, pid, Date.now());
  audit('delete_profile', account.id, { profileId: pid });
  return json({ success: true });
}

/** The name « Lire sur… » and the account page show, same rule as the portal (32 characters). */
async function renameDevice(env: Env, body: any): Promise<Response> {
  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 32) : '';
  if (!name) return json({ error: 'Nom d’appareil requis (32 caractères max).' }, 400);
  const res = await env.DB.prepare('UPDATE sessions SET display_name = ? WHERE id = ? AND account_id = ? AND revoked_at_ms IS NULL')
    .bind(name, String(body.deviceId || ''), String(body.id || '')).run();
  if (res.meta.changes === 0) return json({ error: 'Appareil introuvable.' }, 404);
  audit('rename_device', String(body.id), { deviceId: body.deviceId });
  return json({ success: true });
}

async function changeEmail(env: Env, body: any): Promise<Response> {
  const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: 'Adresse e-mail invalide.' }, 400);
  const account = await findAccount(env, body.id);
  if (!account) return json({ error: 'Compte introuvable.' }, 404);
  const taken = await env.DB.prepare('SELECT 1 FROM accounts WHERE email = ? AND id != ?').bind(email, account.id).first();
  if (taken) return json({ error: 'Un autre compte utilise déjà cette adresse.' }, 409);
  await env.DB.prepare('UPDATE accounts SET email = ? WHERE id = ?').bind(email, account.id).run();
  audit('change_email', account.id);
  return json({ success: true, email });
}

export async function handleAdminApi(request: Request, env: Env, url: URL): Promise<Response> {
  if (!env.ADMIN_PASSWORD) return json({ error: 'Administration désactivée.' }, 503);
  const route = `${request.method} ${url.pathname}`;
  if (route === 'POST /api/admin/login') return login(request, env);
  if (!(await isAdmin(request, env))) return json({ error: 'Session administrateur expirée.' }, 401);

  if (route === 'GET /api/admin/accounts') return listAccounts(env, url.searchParams.get('q') || '');
  if (route === 'GET /api/admin/account') return accountDetail(env, url.searchParams.get('id'));
  if (route === 'GET /api/admin/downloads') return handleDownloadAllowlist(env, route, {});
  if (route === 'GET /api/admin/editorial') return handleEditorialAdmin(env, route, {});
  if (route === 'GET /api/admin/reports') return listReports(env, url.searchParams.get('kind'), url.searchParams.get('account'));
  if (route === 'GET /api/admin/metrics') return metrics(env, Math.min(365, Math.max(1, Number(url.searchParams.get('days')) || 30)));

  const body = request.method === 'POST' ? ((await request.json().catch(() => ({}))) as any) : {};
  switch (route) {
    case 'POST /api/admin/account/plan': return setPlan(env, body);
    case 'POST /api/admin/account/source/remove': return removeSource(env, body);
    case 'POST /api/admin/report/status': return setReportStatus(env, body);
    case 'POST /api/admin/report/replied': return setReportReplied(env, body);
    case 'POST /api/admin/alert/test': return sendSampleAlert(env);
    case 'POST /api/admin/editorial': return handleEditorialAdmin(env, route, body);
    case 'POST /api/admin/downloads/add':
    case 'POST /api/admin/downloads/remove': return handleDownloadAllowlist(env, route, body);
    case 'POST /api/admin/account/password': return resetPassword(env, body);
    case 'POST /api/admin/account/sign-out': return signOutEverywhere(env, body);
    case 'POST /api/admin/account/device/revoke': return revokeDevice(env, body);
    case 'POST /api/admin/account/delete': return deleteAccount(env, body);
    case 'POST /api/admin/account/addon/add': return changeAddon(env, body, true);
    case 'POST /api/admin/account/addon/remove': return changeAddon(env, body, false);
    case 'POST /api/admin/account/profile/rename': return renameProfile(env, body);
    case 'POST /api/admin/account/profile/delete': return deleteProfile(env, body);
    case 'POST /api/admin/account/device/rename': return renameDevice(env, body);
    case 'POST /api/admin/account/email': return changeEmail(env, body);
    default: return json({ error: 'Route introuvable' }, 404);
  }
}
