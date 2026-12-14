/**
 * Cloudflare Worker Backend for Plaid
 * Handles Authentication, Device Flow Pairing (QR Code), and Multi-Device Cloud Sync.
 */

import { renderWebPortal } from './pages/web-portal.ts';
import { renderAdminPortal } from './pages/admin-portal.ts';
import { privacyPolicyHTML, supportPage } from './pages/legal.ts';
import { landingPage } from './pages/landing.ts';
import { clientKey, handleAdminApi } from './admin.ts';
import { serveEditorial } from './editorial.ts';
import { normalizeAddonUrl, profileAddons, canonicalizeAddons, addAddon, removeAddon, deleteProfileEverywhere } from './account-data.ts';
import {
  json,
  hashPassword,
  verifyPassword,
  needsRehash,
  signToken,
  readToken,
  limitsFor,
  effectivePlan,
  parsePlan,
  inferSessionKind,
  cleanLabel,
  MIN_PASSWORD_LENGTH,
  MAX_EXTENSIONS_PER_ACCOUNT,
  DEVICE_FAIR_USE_CAP,
  normalizeProfileId,
  PUBLIC_HOST,
  PUBLIC_ORIGIN,
  LEGACY_HOST,
  APP_ORIGIN,
  portalOrigin,
} from './shared.ts';
import { handleDemoExtension } from './demo-extension.ts';
import { recomputePlan } from './entitlements.ts';
import { verifyAppleTransaction } from './apple-jws.ts';
import { applyAppleTransaction, appleVerifyOptionsFor, handleAppleNotification } from './apple-billing.ts';
import { probeExtensionPlayback } from './extension-probe.ts';
import { downloadAllowlist } from './downloads.ts';
import { recordEvent, APP_EVENTS, appEventsAllowed } from './metrics.ts';
import { submitReport } from './reports.ts';
import { proxyTmdb } from './tmdb-proxy.ts';
import { relayEpisodes } from './episode-numbering.ts';
import { sendCast, nextCast, castStatus, castResult, pulse } from './cast.ts';
import { handleStripeApi, cancelStripeSubscription, stripeBillingState } from './stripe.ts';
import type { Env, PlaidPlan, PlanLimits, SessionKind } from './shared.ts';

export type { Env } from './shared.ts';

async function generateToken(accountId: string, secret: string, sessionId: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  return signToken({ sub: accountId, sid: sessionId, iat: now, exp: now + 60 * 60 * 24 * 365 }, secret);
}

interface TokenClaims {
  accountId: string;
  /** Null for tokens issued before device sessions existed (ADR 0022): they stay valid until they expire. */
  sessionId: string | null;
}

async function verifyToken(token: string, secret: string): Promise<TokenClaims | null> {
  const payload = await readToken(token, secret);
  // Admin tokens carry a role and no account: they must never pass as a sid-less legacy account token.
  if (!payload || payload.role || typeof payload.sub !== 'string') return null;
  return { accountId: payload.sub, sessionId: payload.sid ?? null };
}

/** Writing last-seen on every request would cost a D1 write per call; once every few minutes is enough for a device list. */
const LAST_SEEN_RESOLUTION_MS = 5 * 60 * 1000;

/** « ios 1.5 (202612081154) »; cut short and stripped so a client cannot fill the column with anything else. */
function appVersionHeader(request: Request): string | null {
  const value = (request.headers.get('X-App-Version') || '').replace(/[^\w .()-]/g, '').trim().slice(0, 40);
  return value || null;
}

/** A valid signature is not enough: the token's device session must not have been revoked. */
async function authenticate(token: string, env: Env, request: Request): Promise<TokenClaims | null> {
  const claims = await verifyToken(token, env.JWT_SECRET);
  if (!claims || !claims.sessionId) return claims;
  const session: any = await env.DB.prepare(
    'SELECT revoked_at_ms, last_seen_at_ms, app_version FROM sessions WHERE id = ? AND account_id = ?'
  ).bind(claims.sessionId, claims.accountId).first();
  if (!session || session.revoked_at_ms != null) return null;
  const now = Date.now();
  const version = appVersionHeader(request);
  // Same throttled write as last-seen; a new version is written at once so an update shows without waiting.
  if (now - (session.last_seen_at_ms || 0) > LAST_SEEN_RESOLUTION_MS || (version && version !== session.app_version)) {
    await env.DB.prepare(
      'UPDATE sessions SET last_seen_at_ms = ?, app_version = COALESCE(?, app_version), api_host = ? WHERE id = ?'
    ).bind(now, version, new URL(request.url).hostname, claims.sessionId).run();
  }
  return claims;
}

function resolveSessionKind(request: Request, explicit?: unknown): SessionKind {
  const fromBody = typeof explicit === 'string' ? explicit.toLowerCase() : '';
  if (fromBody === 'tv' || fromBody === 'browser') return fromBody;
  const header = (request.headers.get('X-Client-Kind') || '').trim().toLowerCase();
  if (header === 'tv' || header === 'browser') return header;
  const ua = (request.headers.get('User-Agent') || '').toLowerCase();
  if (ua.includes('apple tv') || ua.includes('appletv') || ua.includes('cfnetwork')) return 'tv';
  return 'browser';
}

/** Prefer the lowercase row when a legacy uppercase twin still exists. */
function dedupeProfilesById(rows: any[]): any[] {
  const byId = new Map<string, any>();
  for (const row of rows) {
    const id = normalizeProfileId(row?.id);
    if (!id) continue;
    const normalized = { ...row, id };
    const prev = byId.get(id);
    if (!prev || String(row.id) === id) byId.set(id, normalized);
  }
  return Array.from(byId.values());
}

async function accountPlan(env: Env, accountId: string): Promise<{ plan: PlaidPlan; limits: PlanLimits; expiresAtMs: number | null }> {
  const row: any = await env.DB.prepare(
    'SELECT plan, plan_expires_at_ms FROM accounts WHERE id = ?'
  ).bind(accountId).first();
  const expiresAtMs = typeof row?.plan_expires_at_ms === 'number' ? row.plan_expires_at_ms : null;
  const plan = effectivePlan(row?.plan, expiresAtMs);
  if (plan === 'free' && parsePlan(row?.plan) !== 'free') {
    // The cached best entitlement just expired: another source (admin, Stripe) may still be active.
    const fresh = await recomputePlan(env, accountId);
    return { plan: fresh.plan, limits: limitsFor(fresh.plan), expiresAtMs: fresh.expiresAtMs };
  }
  return { plan, limits: limitsFor(plan), expiresAtMs };
}

/** Why this token stopped working, for the screens that tell the viewer (ADR 0066). One read, on the 401 path only. */
async function signedOutResponse(token: string, env: Env): Promise<Response> {
  const claims = await verifyToken(token, env.JWT_SECRET);
  const row: any = claims?.sessionId
    ? await env.DB.prepare('SELECT revoked_reason FROM sessions WHERE id = ? AND revoked_at_ms IS NOT NULL').bind(claims.sessionId).first()
    : null;
  return json({ error: 'Non authentifié', ...(row ? { code: 'signed_out', reason: row.revoked_reason === 'limit' ? 'device_limit' : 'removed' } : {}) }, 401);
}

/**
 * Slows guessing: a key that misses `max` times waits `lockMs`. Isolate-local, like the admin login gate: it costs
 * no database write, resets on a cold start and is not shared between isolates. It slows an attack, it does not
 * make one impossible.
 */
class AttemptGate {
  private rows = new Map<string, { misses: number; lockedUntilMs: number }>();
  private max: number;
  private lockMs: number;
  constructor(max: number, lockMs: number) {
    this.max = max;
    this.lockMs = lockMs;
  }

  locked(key: string): boolean {
    return (this.rows.get(key)?.lockedUntilMs ?? 0) > Date.now();
  }

  miss(key: string): void {
    if (this.rows.size > 5000) this.rows.clear();
    const row = this.rows.get(key) || { misses: 0, lockedUntilMs: 0 };
    row.misses += 1;
    if (row.misses >= this.max) {
      row.lockedUntilMs = Date.now() + this.lockMs;
      row.misses = 0;
    }
    this.rows.set(key, row);
  }

  clear(key: string): void {
    this.rows.delete(key);
  }

  reset(): void {
    this.rows.clear();
  }
}

/** Guessing pairing codes: an address that polls 20 unknown codes waits 10 minutes (ADR 0066). */
const pairingGate = new AttemptGate(20, 10 * 60 * 1000);
/** Guessing a password: 8 wrong tries for one address and e-mail, or 40 from one address, wait 15 minutes (ADR 0067). */
const loginGate = new AttemptGate(8, 15 * 60 * 1000);
const loginAddressGate = new AttemptGate(40, 15 * 60 * 1000);
/** Account creation in bulk: 10 accounts from one address, then an hour's wait. */
const registerGate = new AttemptGate(10, 60 * 60 * 1000);
/**
 * Approving codes at random would sign a stranger's waiting TV in to the caller's account: 10 codes that are not
 * waiting, for one account or one address, then 10 minutes (ADR 0098).
 */
const approvalGate = new AttemptGate(10, 10 * 60 * 1000);

/** Test hook: worker tests share one isolate. */
export function resetPairingGate(): void {
  for (const gate of [pairingGate, loginGate, loginAddressGate, registerGate, approvalGate]) gate.reset();
}

/** Opens a device session and returns a token bound to it. Kicks oldest sessions in the same kind pool when over cap. */
async function openSession(
  env: Env,
  accountId: string,
  deviceName: unknown,
  deviceModel: unknown,
  kind: SessionKind = 'browser'
): Promise<{ token: string; sessionId: string; signedOut: string[] }> {
  const { limits } = await accountPlan(env, accountId);
  const signedOut: string[] = [];
  const max = (kind === 'tv' ? limits.maxTVSessions : limits.maxBrowserSessions) ?? DEVICE_FAIR_USE_CAP;
  const active = await env.DB.prepare(
    `SELECT id, COALESCE(display_name, device_name) AS name FROM sessions
     WHERE account_id = ? AND revoked_at_ms IS NULL AND IFNULL(device_kind, 'tv') = ?
     ORDER BY last_seen_at_ms ASC`
  ).bind(accountId, kind).all();
  const overflow = (active.results?.length || 0) + 1 - max;
  if (overflow > 0) {
    await recordEvent(env, 'limit_kick', accountId, { kind });
    const now = Date.now();
    for (let i = 0; i < overflow; i++) {
      const row = active.results[i] as any;
      if (!row?.id) break;
      await env.DB.prepare(
        "UPDATE sessions SET revoked_at_ms = ?, revoked_reason = 'limit' WHERE id = ? AND account_id = ? AND revoked_at_ms IS NULL"
      ).bind(now, row.id, accountId).run();
      signedOut.push(row.name);
    }
  }

  const sessionId = crypto.randomUUID();
  const now = Date.now();
  // Sessions signed out more than a month ago serve nothing (the admin shows a week): they go at the next sign-in.
  await env.DB.prepare('DELETE FROM sessions WHERE account_id = ? AND revoked_at_ms < ?')
    .bind(accountId, now - 30 * 24 * 60 * 60 * 1000).run();
  const fallbackName = kind === 'tv' ? 'Apple TV' : 'Navigateur web';
  await env.DB.prepare(
    `INSERT INTO sessions (id, account_id, device_name, device_model, device_kind, created_at_ms, last_seen_at_ms)
     VALUES (?, ?, ?, ?, ?, ?, ?)`
  ).bind(sessionId, accountId, cleanLabel(deviceName, fallbackName), cleanLabel(deviceModel, ''), kind, now, now).run();
  return { sessionId, token: await generateToken(accountId, env.JWT_SECRET, sessionId), signedOut };
}

async function issueToken(
  env: Env,
  accountId: string,
  deviceName: unknown,
  deviceModel: unknown,
  kind: SessionKind = 'browser'
): Promise<{ token: string; signedOut?: string[] }> {
  const { token, signedOut } = await openSession(env, accountId, deviceName, deviceModel, kind);
  // Names of the screens this sign-in pushed out of the plan's device limit, so the app can say so (ADR 0066).
  return signedOut.length ? { token, signedOut } : { token };
}

/** Prefer the client header; otherwise the last pairing name (Apple TV sends UIDevice.current.name there). */
async function resolveDeviceIdentity(
  env: Env,
  accountId: string,
  request: Request
): Promise<{ name: string; model: string }> {
  const headerName = (request.headers.get('X-Device-Name') || '').trim();
  const headerModel = (request.headers.get('X-Device-Model') || '').trim();
  if (headerName) {
    return { name: cleanLabel(headerName, 'Apple TV'), model: cleanLabel(headerModel, '') };
  }
  const paired: any = await env.DB.prepare(
    `SELECT device_name FROM pairing_codes
     WHERE account_id = ? AND IFNULL(device_name, '') != ''
     ORDER BY expires_at DESC LIMIT 1`
  ).bind(accountId).first();
  if (paired?.device_name) {
    return { name: cleanLabel(paired.device_name, 'Apple TV'), model: '' };
  }
  return { name: 'Apple TV', model: '' };
}

/** Keep the listed name in sync when the device starts sending X-Device-* headers. */
async function refreshSessionIdentity(env: Env, sessionId: string, request: Request): Promise<void> {
  const headerName = (request.headers.get('X-Device-Name') || '').trim();
  if (!headerName) return;
  const name = cleanLabel(headerName, '');
  const model = cleanLabel(request.headers.get('X-Device-Model'), '');
  if (!name) return;
  const kind = resolveSessionKind(request);
  // An app session never becomes a browser one: the header would otherwise move it out of the plan's device limit.
  // Only when something changed: this ran on every account, devices and sync request and was 77 % of the database's
  // writes (measured 2026-11-26), the first free-plan ceiling a growing audience would hit. `authenticate` keeps
  // last-seen current.
  await env.DB.prepare(
    `UPDATE sessions SET
       device_name = ?,
       device_model = CASE WHEN ? != '' THEN ? ELSE device_model END,
       device_kind = CASE WHEN device_kind = 'tv' THEN 'tv' ELSE ? END
     WHERE id = ?
       AND (device_name != ? OR (device_kind != 'tv' AND device_kind != ?) OR (? != '' AND IFNULL(device_model, '') != ?))`
  ).bind(name, model, model, kind, sessionId, name, kind, model, model).run();
}

/** Pre-ADR-0022 JWTs have no sid: mint a session so the device list is not empty forever. */
async function upgradeLegacySession(
  env: Env,
  session: TokenClaims,
  request: Request
): Promise<{ sessionId: string; token: string } | null> {
  if (session.sessionId) {
    await refreshSessionIdentity(env, session.sessionId, request);
    return null;
  }
  const { name: deviceName, model: deviceModel } = await resolveDeviceIdentity(env, session.accountId, request);

  // Reuse by name so a legacy client that never stores the new token does not spawn a row per request.
  let existing: any = await env.DB.prepare(
    'SELECT id FROM sessions WHERE account_id = ? AND revoked_at_ms IS NULL AND device_name = ? ORDER BY last_seen_at_ms DESC LIMIT 1'
  ).bind(session.accountId, deviceName).first();

  // Claim the placeholder row created before we had a real name.
  if (!existing?.id && deviceName !== 'Appareil') {
    existing = await env.DB.prepare(
      `SELECT id FROM sessions
       WHERE account_id = ? AND revoked_at_ms IS NULL AND device_name = 'Appareil'
       ORDER BY last_seen_at_ms DESC LIMIT 1`
    ).bind(session.accountId).first();
  }

  if (existing?.id) {
    const now = Date.now();
    const kind = resolveSessionKind(request);
    await env.DB.prepare(
      `UPDATE sessions SET
         device_name = ?,
         device_model = CASE WHEN ? != '' THEN ? ELSE device_model END,
         device_kind = ?,
         last_seen_at_ms = ?
       WHERE id = ?`
    ).bind(deviceName, deviceModel, deviceModel, kind, now, existing.id).run();
    return { sessionId: existing.id, token: await generateToken(session.accountId, env.JWT_SECRET, existing.id) };
  }
  return openSession(env, session.accountId, deviceName, deviceModel, resolveSessionKind(request));
}

/** Profile ids deleted on any device or on the web: they must never be recreated by a later push. */
async function deletedProfileIds(env: Env, accountId: string): Promise<Set<string>> {
  const rows = await env.DB.prepare(
    "SELECT entity_id FROM sync_tombstones WHERE account_id = ? AND entity_type = 'profile'"
  ).bind(accountId).all();
  return new Set(
    rows.results
      .map((r: any) => normalizeProfileId(r.entity_id) || String(r.entity_id).toLowerCase())
      .filter(Boolean)
  );
}

/** A household rates a few hundred titles at most: a bigger push is cut, never failed. */
const MAX_FEEDBACK_PER_PUSH = 2000;

/** Binds account id, lowercase profile id, entity type and entity id, in that order. */
const TOMBSTONE_KEY = 'account_id = ? AND lower(profile_id) = ? AND entity_type = ? AND entity_id = ?';
const NO_TOMBSTONE = `NOT EXISTS (SELECT 1 FROM sync_tombstones WHERE ${TOMBSTONE_KEY})`;

function htmlPage(body: string): Response {
  return new Response(body, {
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      // Corporate proxies / Safari otherwise keep serving a stale foyer page after deploy.
      'Cache-Control': 'no-store, no-cache, must-revalidate',
      'Pragma': 'no-cache',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
    },
  });
}

const LEGACY_HTML_PATHS = new Set(['/', '/pair', '/admin', '/privacy', '/privacy/', '/support', '/support/']);
const PORTAL_PATHS = new Set(['/', '/pair', '/admin']);

/**
 * Pages for people that answer on another host, or null. The old host sends them to plaidtv.com (ADR 0077), the
 * portal and admin to app.plaidtv.com (ADR 0081); the API, /demo and /tv never move, for installed apps.
 */
function movedPageOrigin(url: URL): string | null {
  if (url.hostname === `www.${PUBLIC_HOST}`) return PUBLIC_ORIGIN;
  if (url.hostname === LEGACY_HOST && LEGACY_HTML_PATHS.has(url.pathname)) {
    return PORTAL_PATHS.has(url.pathname) ? APP_ORIGIN : PUBLIC_ORIGIN;
  }
  if (url.hostname === PUBLIC_HOST && url.pathname !== '/' && PORTAL_PATHS.has(url.pathname)) return APP_ORIGIN;
  return null;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === 'OPTIONS') {
      return new Response(null, {
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
          'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Device-Name, X-Device-Model, X-Client-Kind, X-App-Version',
        },
      });
    }

    const moved = request.method === 'GET' ? movedPageOrigin(url) : null;
    if (moved) return Response.redirect(`${moved}${url.pathname}${url.search}`, 301);

    // MARK: - Product page: plaidtv.com/ is the landing page; the portal answers on its own host (ADR 0081).
    if (url.pathname === '/' && url.hostname === PUBLIC_HOST) {
      return new Response(landingPage, {
        headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=300' },
      });
    }

    // MARK: - Web Companion Interface (HTML pour iPhone/Mac lors du scan QR)
    if (url.pathname === '/' || url.pathname === '/pair') {
      return htmlPage(renderWebPortal(url.searchParams.get('code') || ''));
    }

    // MARK: - Admin console (HTML) and its API
    if (url.pathname === '/admin') {
      return htmlPage(renderAdminPortal());
    }
    if (url.pathname.startsWith('/api/admin/')) {
      return handleAdminApi(request, env, url);
    }

    if (url.pathname === '/api/editorial' && request.method === 'GET') {
      return serveEditorial(env);
    }

    if (url.pathname.startsWith('/demo')) {
      const demo = handleDemoExtension(url.pathname);
      if (demo) return demo;
    }

    if (url.pathname === '/privacy' || url.pathname === '/privacy/') {
      return new Response(privacyPolicyHTML, {
        headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' },
      });
    }

    if (url.pathname === '/support' || url.pathname === '/support/') {
      return new Response(supportPage(env.TURNSTILE_SITE_KEY), {
        headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' },
      });
    }

    // Helper auth header
    const authHeader = request.headers.get('Authorization') || '';
    const token = authHeader.replace(/^Bearer\s+/i, '');

    // MARK: - POST /api/auth/register
    if (url.pathname === '/api/auth/register' && request.method === 'POST') {
      const { email, password, deviceName, deviceModel, clientKind } = (await request.json().catch(() => ({}))) as any;
      if (typeof email !== 'string' || typeof password !== 'string' || !email || password.length < MIN_PASSWORD_LENGTH) {
        return json({ error: 'Email invalide ou mot de passe trop court (6 car. min).' }, 400);
      }
      const address = clientKey(request);
      if (registerGate.locked(address)) return json({ error: 'Trop de comptes créés depuis cette connexion. Réessayez plus tard.' }, 429);
      const existing = await env.DB.prepare('SELECT id FROM accounts WHERE email = ?').bind(email.toLowerCase()).first();
      if (existing) {
        return json({ error: 'Un compte existe déjà avec cette adresse email.' }, 409);
      }
      const accountId = crypto.randomUUID();
      const pwHash = await hashPassword(password, env.PASSWORD_PEPPER);
      await env.DB.prepare('INSERT INTO accounts (id, email, password_hash) VALUES (?, ?, ?)')
        .bind(accountId, email.toLowerCase(), pwHash)
        .run();

      registerGate.miss(address);
      const kind = resolveSessionKind(request, clientKind);
      const issued = await issueToken(env, accountId, deviceName, deviceModel, kind);
      return json({ ...issued, accountId, email: email.toLowerCase() });
    }

    // MARK: - POST /api/auth/login
    if (url.pathname === '/api/auth/login' && request.method === 'POST') {
      const { email, password, deviceName, deviceModel, clientKind } = (await request.json().catch(() => ({}))) as any;
      if (typeof email !== 'string' || typeof password !== 'string' || !email || !password) return json({ error: 'Identifiants requis.' }, 400);
      const address = clientKey(request);
      const attempt = `${address}|${email.toLowerCase()}`;
      if (loginGate.locked(attempt) || loginAddressGate.locked(address)) {
        return json({ error: 'Trop de tentatives. Réessayez dans quelques minutes.' }, 429);
      }
      const account: any = await env.DB.prepare('SELECT id, email, password_hash FROM accounts WHERE email = ?')
        .bind(String(email).toLowerCase())
        .first();
      if (!account || !(await verifyPassword(password, account.password_hash, env.PASSWORD_PEPPER))) {
        loginGate.miss(attempt);
        loginAddressGate.miss(address);
        return json({ error: 'Email ou mot de passe incorrect.' }, 401);
      }
      loginGate.clear(attempt);
      if (needsRehash(account.password_hash)) {
        await env.DB.prepare('UPDATE accounts SET password_hash = ? WHERE id = ?')
          .bind(await hashPassword(password, env.PASSWORD_PEPPER), account.id)
          .run();
      }
      const kind = resolveSessionKind(request, clientKind);
      const issued = await issueToken(env, account.id, deviceName, deviceModel, kind);
      return json({ ...issued, accountId: account.id, email: account.email });
    }

    // MARK: - POST /api/device/code (Apple TV demande un code d'appairage)
    if (url.pathname === '/api/device/code' && request.method === 'POST') {
      const body = (await request.json().catch(() => ({}))) as any;
      const deviceName = body.deviceName || 'Apple TV';
      const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString(); // 10 minutes
      // Codes dead for an hour free their number: left in place, a drawn number that was ever used failed the
      // INSERT (500), and the 9,000 numbers would have run out. A screen still polling gets « expired » meanwhile.
      await env.DB.prepare('DELETE FROM pairing_codes WHERE expires_at < ?')
        .bind(new Date(Date.now() - 60 * 60 * 1000).toISOString()).run();
      // Builds that ask for it get a secret their polls must carry: knowing the 4 digits is then not enough to
      // collect the token (ADR 0066). Older builds poll with the code alone.
      const pollSecret = body.secure === true ? crypto.randomUUID() : null;
      for (let attempt = 0; attempt < 5; attempt++) {
        // Short pairing code, e.g. PLAID-4821
        const code = `PLAID-${1000 + (crypto.getRandomValues(new Uint32Array(1))[0] % 9000)}`;
        const inserted = await env.DB.prepare(
          'INSERT OR IGNORE INTO pairing_codes (code, status, device_name, expires_at, poll_secret) VALUES (?, ?, ?, ?, ?)'
        ).bind(code, 'pending', deviceName, expiresAt, pollSecret).run();
        if (inserted.meta.changes === 0) continue; // number in use: draw another
        const verifyUrl = `${portalOrigin(url)}/pair?code=${code}`;
        return json({ code, verifyUrl, expiresIn: 600, ...(pollSecret ? { pollSecret } : {}) });
      }
      return json({ error: 'Réessayez dans un instant.' }, 503);
    }

    // MARK: - POST /api/device/poll (Apple TV vérifie si le code a été validé)
    if (url.pathname === '/api/device/poll' && request.method === 'POST') {
      const { code, deviceName, deviceModel, secret } = (await request.json().catch(() => ({}))) as any;
      if (!code) return json({ error: 'Code requis' }, 400);
      const pollerKey = clientKey(request);
      if (pairingGate.locked(pollerKey)) return json({ error: 'Trop de tentatives. Réessayez plus tard.' }, 429);

      const entry: any = await env.DB.prepare(
        'SELECT account_id, status, expires_at, device_name, poll_secret FROM pairing_codes WHERE code = ?'
      )
        .bind(String(code))
        .first();

      // A wrong secret answers like an unknown code: nothing tells a guesser the number exists.
      if (!entry || (entry.poll_secret && entry.poll_secret !== secret)) {
        pairingGate.miss(pollerKey);
        return json({ error: 'Code inconnu ou expiré' }, 404);
      }

      if (new Date(entry.expires_at) < new Date()) {
        return json({ status: 'expired' });
      }

      if (entry.status === 'consumed') {
        return json({ status: 'expired' });
      }

      // Refused from the phone: older screens read « expired », newer ones say it was refused (ADR 0098).
      if (entry.status === 'denied') {
        return json({ status: 'expired', reason: 'denied' });
      }

      if (entry.status === 'authorized' && entry.account_id) {
        // A code yields one token: replaying the poll must not open a second session.
        const consumed = await env.DB.prepare(
          "UPDATE pairing_codes SET status = 'consumed' WHERE code = ? AND status = 'authorized'"
        ).bind(code).run();
        if (consumed.meta.changes === 0) return json({ status: 'expired' });
        const account: any = await env.DB.prepare('SELECT email FROM accounts WHERE id = ?')
          .bind(entry.account_id)
          .first();
        const issued = await issueToken(env, entry.account_id, deviceName || entry.device_name, deviceModel, 'tv');
        return json({ status: 'authorized', ...issued, email: account?.email });
      }

      return json({ status: 'pending' });
    }

    // MARK: - POST /api/device/lookup | confirm | deny (the signed-in phone or browser answers a waiting screen)
    // lookup shows which screen asks before anything is approved; confirm signs it in to the caller's account;
    // deny ends the code. All three act only on a code that is still waiting and not expired (ADR 0098).
    const pairingAnswer = /^\/api\/device\/(lookup|confirm|deny)$/.exec(url.pathname)?.[1];
    if (pairingAnswer && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { code } = (await request.json().catch(() => ({}))) as any;
      if (!code) return json({ error: 'Code requis' }, 400);

      const gateKeys = [`account:${accountId}`, `address:${clientKey(request)}`];
      if (gateKeys.some((key) => approvalGate.locked(key))) {
        return json({ error: 'Trop de tentatives. Réessayez dans quelques minutes.' }, 429);
      }
      const now = new Date().toISOString();

      if (pairingAnswer === 'lookup') {
        const entry: any = await env.DB.prepare(
          "SELECT device_name, expires_at FROM pairing_codes WHERE code = ? AND status = 'pending' AND expires_at > ?"
        ).bind(String(code), now).first();
        if (!entry) {
          gateKeys.forEach((key) => approvalGate.miss(key));
          return json({ error: 'Code inconnu ou expiré' }, 404);
        }
        const expiresIn = Math.max(0, Math.round((new Date(entry.expires_at).getTime() - Date.now()) / 1000));
        return json({ deviceName: entry.device_name || 'Apple TV', expiresIn });
      }

      const res = await env.DB.prepare(
        "UPDATE pairing_codes SET status = ?, account_id = ? WHERE code = ? AND status = 'pending' AND expires_at > ?"
      )
        .bind(pairingAnswer === 'confirm' ? 'authorized' : 'denied', pairingAnswer === 'confirm' ? accountId : null, String(code), now)
        .run();

      if (res.meta.changes === 0) {
        gateKeys.forEach((key) => approvalGate.miss(key));
        return json({ error: 'Code invalide ou déjà utilisé' }, 400);
      }

      return pairingAnswer === 'confirm'
        ? json({ success: true, message: 'Apple TV jumelée avec succès !' })
        : json({ success: true });
    }

    // MARK: - GET /api/account (Données du compte connecté pour le web)
    if (url.pathname === '/api/account' && request.method === 'GET') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId || !session) return signedOutResponse(token, env);

      const upgraded = await upgradeLegacySession(env, session, request);

      const account: any = await env.DB.prepare('SELECT email, nickname, plan, plan_expires_at_ms FROM accounts WHERE id = ?')
        .bind(accountId)
        .first();
      const { plan, limits, expiresAtMs } = await accountPlan(env, accountId);

      const profiles = await env.DB.prepare('SELECT id, name, avatar_json, sort_order FROM profiles WHERE account_id = ? ORDER BY sort_order ASC')
        .bind(accountId)
        .all();

      const addonUrls = await canonicalizeAddons(env, accountId);

      return json({
        email: account?.email || '',
        nickname: account?.nickname || '',
        plan,
        planExpiresAtMs: expiresAtMs,
        limits,
        billing: await stripeBillingState(env, accountId),
        profiles: dedupeProfilesById(profiles.results as any[]),
        addons: addonUrls,
        profileAddons: await profileAddons(env, accountId),
        downloadAllowlist: await downloadAllowlist(env),
        ...(upgraded ? { token: upgraded.token } : {}),
      });
    }

    // MARK: - POST /api/account/nickname
    if (url.pathname === '/api/account/nickname' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { nickname } = (await request.json().catch(() => ({}))) as any;
      const clean = (nickname || '').trim();

      await env.DB.prepare('UPDATE accounts SET nickname = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?')
        .bind(clean, accountId)
        .run();

      return json({ success: true, nickname: clean });
    }

    // MARK: - POST /api/account/password
    if (url.pathname === '/api/account/password' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { currentPassword, newPassword } = (await request.json().catch(() => ({}))) as any;
      if (!currentPassword || !newPassword) {
        return json({ error: 'Veuillez renseigner tous les champs de mot de passe.' }, 400);
      }
      if (newPassword.length < MIN_PASSWORD_LENGTH) {
        return json({ error: 'Le nouveau mot de passe doit comporter au moins 6 caractères.' }, 400);
      }

      const account: any = await env.DB.prepare('SELECT id, password_hash FROM accounts WHERE id = ?')
        .bind(accountId)
        .first();

      if (!account || !(await verifyPassword(currentPassword, account.password_hash, env.PASSWORD_PEPPER))) {
        return json({ error: 'Le mot de passe actuel est incorrect.' }, 400);
      }

      const newHash = await hashPassword(newPassword, env.PASSWORD_PEPPER);
      await env.DB.prepare('UPDATE accounts SET password_hash = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?')
        .bind(newHash, accountId)
        .run();

      return json({ success: true, message: 'Mot de passe modifié avec succès.' });
    }

    // MARK: - POST /api/account/profile (Créer ou modifier un profil)
    if (url.pathname === '/api/account/profile' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { id, name, avatar } = (await request.json().catch(() => ({}))) as any;
      const cleanName = (name || '').trim();
      if (!cleanName) return json({ error: 'Le nom du profil ne peut pas être vide.' }, 400);
      if (cleanName.length > 16) return json({ error: 'Le nom est trop long (16 caractères maximum).' }, 400);

      const profileId = normalizeProfileId(id) || crypto.randomUUID().toLowerCase();
      let avatarJson: string;
      if (avatar && typeof avatar === 'object') {
        avatarJson = JSON.stringify(avatar);
      } else if (id) {
        // Rename-only updates must keep the existing avatar (TV contract).
        const existing: any = await env.DB.prepare(
          'SELECT avatar_json FROM profiles WHERE account_id = ? AND lower(id) = ?'
        ).bind(accountId, profileId).first();
        avatarJson = existing?.avatar_json || JSON.stringify({ color: 'blue', symbol: 'face.smiling' });
      } else {
        avatarJson = JSON.stringify({ color: 'blue', symbol: 'face.smiling' });
      }

      if (!id) {
        const { plan, limits } = await accountPlan(env, accountId);
        const countRes: any = await env.DB.prepare(
          'SELECT COUNT(DISTINCT lower(id)) AS c FROM profiles WHERE account_id = ?'
        ).bind(accountId).first();
        const count = Number(countRes?.c ?? 0);
        if (count >= limits.maxProfiles) {
          return json({
            error: `Nombre maximum de profils atteint (${limits.maxProfiles} en ${plan}).`,
            code: 'plan_limit',
            plan,
            limits,
          }, 403);
        }
      } else {
        // Collapse a legacy uppercase row into the canonical lowercase id before upsert.
        await env.DB.prepare(
          'DELETE FROM profiles WHERE account_id = ? AND lower(id) = ? AND id != ?'
        ).bind(accountId, profileId, profileId).run();
      }

      await env.DB.prepare(`
        INSERT INTO profiles (account_id, id, name, avatar_json, sort_order, updated_at)
        VALUES (?, ?, ?, ?, 0, CURRENT_TIMESTAMP)
        ON CONFLICT(account_id, id) DO UPDATE SET
          name = excluded.name,
          avatar_json = excluded.avatar_json,
          updated_at = CURRENT_TIMESTAMP
      `).bind(accountId, profileId, cleanName, avatarJson).run();

      return json({ success: true, id: profileId, name: cleanName });
    }

    // MARK: - DELETE /api/account/profile
    if (url.pathname === '/api/account/profile' && request.method === 'DELETE') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { id } = (await request.json().catch(() => ({}))) as any;
      if (!id) return json({ error: 'Identifiant de profil requis.' }, 400);

      const countRes: any = await env.DB.prepare(
        'SELECT COUNT(DISTINCT lower(id)) as c FROM profiles WHERE account_id = ?'
      ).bind(accountId).first();
      if (countRes && Number(countRes.c) <= 1) {
        return json({ error: 'Impossible de supprimer le dernier profil restant.' }, 400);
      }

      await deleteProfileEverywhere(env, accountId, id, Date.now());

      return json({ success: true });
    }

    // MARK: - POST /api/account/addons
    if (url.pathname === '/api/account/addons' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { manifestUrl, profileId } = (await request.json().catch(() => ({}))) as any;
      const added = await addAddon(env, accountId, manifestUrl, profileId);
      if (!added.ok) return json({ error: added.error, ...(added.code ? { code: added.code } : {}) }, added.status);
      const { plan, limits } = await accountPlan(env, accountId);
      return json({ success: true, manifestUrl: added.manifestUrl, ...(added.profileId ? { profileId: added.profileId } : {}), plan, limits });
    }

    // MARK: - DELETE /api/account/addons
    if (url.pathname === '/api/account/addons' && request.method === 'DELETE') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId) return json({ error: 'Non authentifié' }, 401);

      const { manifestUrl, profileId } = (await request.json().catch(() => ({}))) as any;
      const removed = await removeAddon(env, accountId, manifestUrl, profileId);
      if (!removed.ok) return json({ error: removed.error }, removed.status);
      return json({ success: true });
    }

    // MARK: - GET /api/sync/pull (Récupération des données du foyer)
    if (url.pathname === '/api/sync/pull' && request.method === 'GET') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId || !session) return json({ error: 'Non authentifié' }, 401);
      const { plan, limits } = await accountPlan(env, accountId);
      if (!limits.cloudSync) {
        return json({ error: 'La synchronisation cloud est réservée à Pro et Ultra.', code: 'plan_required', plan, limits }, 402);
      }
      const upgraded = await upgradeLegacySession(env, session, request);

      const profiles = await env.DB.prepare('SELECT id, name, avatar_json, sort_order FROM profiles WHERE account_id = ? ORDER BY sort_order ASC')
        .bind(accountId)
        .all();

      const progress = await env.DB.prepare('SELECT profile_id, video_id, item_json, position, duration, updated_at, updated_at_ms FROM playback_progress WHERE account_id = ?')
        .bind(accountId)
        .all();

      const myList = await env.DB.prepare('SELECT profile_id, item_id, item_json, added_at, updated_at_ms FROM my_list WHERE account_id = ? ORDER BY added_at DESC')
        .bind(accountId)
        .all();

      const feedback = await env.DB.prepare('SELECT profile_id, title_id, value, item_json, updated_at_ms FROM title_feedback WHERE account_id = ?')
        .bind(accountId)
        .all();

      const tombstones = await env.DB.prepare('SELECT profile_id, entity_type, entity_id, deleted_at_ms FROM sync_tombstones WHERE account_id = ?')
        .bind(accountId)
        .all();

      const deletedMyList = tombstones.results
        .filter((r: any) => r.entity_type === 'my_list')
        .map((r: any) => ({ profile_id: r.profile_id, item_id: r.entity_id, deleted_at_ms: r.deleted_at_ms }));

      const deletedProgress = tombstones.results
        .filter((r: any) => r.entity_type === 'progress')
        .map((r: any) => ({ profile_id: r.profile_id, video_id: r.entity_id, deleted_at_ms: r.deleted_at_ms }));

      const deletedProfiles = tombstones.results
        .filter((r: any) => r.entity_type === 'profile')
        .map((r: any) => ({ id: r.entity_id, deleted_at_ms: r.deleted_at_ms }));

      const addonUrls = await canonicalizeAddons(env, accountId);

      return json({
        plan,
        limits,
        profiles: dedupeProfilesById(profiles.results as any[]),
        deletedProfiles: deletedProfiles.map((d: any) => ({
          ...d,
          id: normalizeProfileId(d.id) || d.id,
        })),
        progress: progress.results,
        myList: myList.results,
        deletedMyList,
        feedback: feedback.results,
        deletedProgress,
        addons: addonUrls,
        profileAddons: await profileAddons(env, accountId),
        downloadAllowlist: await downloadAllowlist(env),
        ...(upgraded ? { token: upgraded.token } : {}),
      });
    }

    // MARK: - POST /api/sync/push (Envoi des modifications locales de l'Apple TV)
    if (url.pathname === '/api/sync/push' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      const accountId = session?.accountId;
      if (!accountId || !session) return json({ error: 'Non authentifié' }, 401);
      const { plan, limits: pushLimits } = await accountPlan(env, accountId);
      if (!pushLimits.cloudSync) {
        return json({ error: 'La synchronisation cloud est réservée à Pro et Ultra.', code: 'plan_required', plan, limits: pushLimits }, 402);
      }
      const upgraded = await upgradeLegacySession(env, session, request);

      const data = (await request.json().catch(() => null)) as any;
      if (!data || typeof data !== 'object') return json({ error: 'Requête invalide.' }, 400);

      // 0. Profils supprimés (tombstones) : appliqués avant tout le reste
      if (Array.isArray(data.deletedProfiles)) {
        for (const del of data.deletedProfiles) {
          if (!del.id) continue;
          const delMs = typeof del.deletedAtMs === 'number' ? del.deletedAtMs : Date.now();
          await deleteProfileEverywhere(env, accountId, del.id, delMs);
        }
      }
      const deletedProfiles = await deletedProfileIds(env, accountId);
      const isLive = (profileId: unknown) => {
        const pid = normalizeProfileId(profileId) || String(profileId || '').toLowerCase();
        return !!pid && !deletedProfiles.has(pid);
      };

      // Every write goes into one D1 batch, run in order: hundreds of awaited queries cost ~130 ms of CPU,
      // over the Workers Free budget (ADR 0052). Tombstone rules are checked inside the SQL instead of read first.
      const writes: D1PreparedStatement[] = [];

      // 1. Profils (updates always OK; new ids only while under plan cap)
      let skippedProfiles = 0;
      if (Array.isArray(data.profiles)) {
        const existingProfileRows = await env.DB.prepare(
          'SELECT id FROM profiles WHERE account_id = ?'
        ).bind(accountId).all();
        const existingProfileIds = new Set(
          existingProfileRows.results
            .map((r: any) => normalizeProfileId(r.id))
            .filter((id: string | null): id is string => !!id)
        );
        let profileSlots = Math.max(0, pushLimits.maxProfiles - existingProfileIds.size);
        skippedProfiles = 0;
        for (const p of data.profiles) {
          const pid = normalizeProfileId(p.id);
          if (!pid || !isLive(pid)) continue;
          const isExisting = existingProfileIds.has(pid);
          if (!isExisting) {
            if (profileSlots <= 0) {
              // Over the plan's profile limit: said in the answer, where it used to be dropped without a word.
              skippedProfiles += 1;
              continue;
            }
            profileSlots -= 1;
            existingProfileIds.add(pid);
          } else {
            writes.push(env.DB.prepare(
              'DELETE FROM profiles WHERE account_id = ? AND lower(id) = ? AND id != ?'
            ).bind(accountId, pid, pid));
          }
          writes.push(env.DB.prepare(`
            INSERT INTO profiles (account_id, id, name, avatar_json, sort_order, updated_at)
            VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
            ON CONFLICT(account_id, id) DO UPDATE SET
              name = excluded.name,
              avatar_json = excluded.avatar_json,
              sort_order = excluded.sort_order,
              updated_at = CURRENT_TIMESTAMP
          `).bind(accountId, pid, p.name, JSON.stringify(p.avatar), p.sortOrder || 0));
        }
      }

      // 2a. Suppressions de progression de lecture (tombstones)
      if (Array.isArray(data.deletedProgress)) {
        for (const del of data.deletedProgress) {
          const pid = normalizeProfileId(del.profileId);
          if (!pid || !isLive(pid) || !del.videoId) continue;
          const delMs = typeof del.deletedAtMs === 'number' ? del.deletedAtMs : Date.now();
          writes.push(
            env.DB.prepare(
              'DELETE FROM playback_progress WHERE account_id = ? AND lower(profile_id) = ? AND video_id = ? AND (updated_at_ms IS NULL OR updated_at_ms <= ?)'
            ).bind(accountId, pid, del.videoId, delMs),
            // A row newer than the deletion survived the line above: it keeps the item alive, so no tombstone.
            env.DB.prepare(`
              INSERT INTO sync_tombstones (account_id, profile_id, entity_type, entity_id, deleted_at_ms)
              SELECT ?, ?, 'progress', ?, ?
              WHERE NOT EXISTS (SELECT 1 FROM playback_progress WHERE account_id = ? AND lower(profile_id) = ? AND video_id = ?)
              ON CONFLICT(account_id, profile_id, entity_type, entity_id) DO UPDATE SET
                deleted_at_ms = MAX(deleted_at_ms, excluded.deleted_at_ms)
            `).bind(accountId, pid, del.videoId, delMs, accountId, pid, del.videoId),
          );
        }
      }

      // 2b. Progression de lecture
      if (Array.isArray(data.progress)) {
        for (const pr of data.progress) {
          const pid = normalizeProfileId(pr.profileId);
          if (!pid || !isLive(pid)) continue;
          const itemJson = typeof pr.item === 'string' ? pr.item : JSON.stringify(pr.item);
          const updatedAtMs = typeof pr.updatedAtMs === 'number' ? pr.updatedAtMs : Date.now();
          const tombstone = [accountId, pid, 'progress', pr.videoId];
          writes.push(
            // An older tombstone loses to this write; one as new or newer stays and blocks the next two statements.
            env.DB.prepare(`DELETE FROM sync_tombstones WHERE ${TOMBSTONE_KEY} AND deleted_at_ms < ?`).bind(...tombstone, updatedAtMs),
            // Drop legacy uppercase twin rows so ON CONFLICT hits the canonical id.
            env.DB.prepare(
              `DELETE FROM playback_progress WHERE account_id = ? AND lower(profile_id) = ? AND profile_id != ? AND video_id = ? AND ${NO_TOMBSTONE}`
            ).bind(accountId, pid, pid, pr.videoId, ...tombstone),
            env.DB.prepare(`
              INSERT INTO playback_progress (account_id, profile_id, video_id, item_json, position, duration, updated_at, updated_at_ms)
              SELECT ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP, ?
              WHERE ${NO_TOMBSTONE}
              ON CONFLICT(account_id, profile_id, video_id) DO UPDATE SET
                position = CASE WHEN excluded.updated_at_ms >= COALESCE(updated_at_ms, 0) THEN excluded.position ELSE position END,
                duration = CASE WHEN excluded.updated_at_ms >= COALESCE(updated_at_ms, 0) THEN excluded.duration ELSE duration END,
                item_json = CASE WHEN excluded.updated_at_ms >= COALESCE(updated_at_ms, 0) THEN excluded.item_json ELSE item_json END,
                updated_at_ms = MAX(COALESCE(updated_at_ms, 0), excluded.updated_at_ms),
                updated_at = CURRENT_TIMESTAMP
            `).bind(accountId, pid, pr.videoId, itemJson, pr.position, pr.duration, updatedAtMs, ...tombstone),
          );
        }
      }

      // 3a. Suppressions de Ma liste (tombstones)
      if (Array.isArray(data.deletedMyList)) {
        for (const del of data.deletedMyList) {
          const pid = normalizeProfileId(del.profileId);
          if (!pid || !isLive(pid) || !del.itemId) continue;
          const delMs = typeof del.deletedAtMs === 'number' ? del.deletedAtMs : Date.now();
          writes.push(
            env.DB.prepare(
              'DELETE FROM my_list WHERE account_id = ? AND lower(profile_id) = ? AND item_id = ? AND (updated_at_ms IS NULL OR updated_at_ms <= ?)'
            ).bind(accountId, pid, del.itemId, delMs),
            env.DB.prepare(`
              INSERT INTO sync_tombstones (account_id, profile_id, entity_type, entity_id, deleted_at_ms)
              SELECT ?, ?, 'my_list', ?, ?
              WHERE NOT EXISTS (SELECT 1 FROM my_list WHERE account_id = ? AND lower(profile_id) = ? AND item_id = ?)
              ON CONFLICT(account_id, profile_id, entity_type, entity_id) DO UPDATE SET
                deleted_at_ms = MAX(deleted_at_ms, excluded.deleted_at_ms)
            `).bind(accountId, pid, del.itemId, delMs, accountId, pid, del.itemId),
          );
        }
      }

      // 3b. Ma liste
      if (Array.isArray(data.myList)) {
        for (const ml of data.myList) {
          const pid = normalizeProfileId(ml.profileId);
          if (!pid || !isLive(pid)) continue;
          const itemJson = typeof ml.item === 'string' ? ml.item : JSON.stringify(ml.item);
          const addedAtMs = typeof ml.addedAtMs === 'number' ? ml.addedAtMs : Date.now();
          const tombstone = [accountId, pid, 'my_list', ml.itemId];
          writes.push(
            env.DB.prepare(`DELETE FROM sync_tombstones WHERE ${TOMBSTONE_KEY} AND deleted_at_ms < ?`).bind(...tombstone, addedAtMs),
            env.DB.prepare(
              `DELETE FROM my_list WHERE account_id = ? AND lower(profile_id) = ? AND profile_id != ? AND item_id = ? AND ${NO_TOMBSTONE}`
            ).bind(accountId, pid, pid, ml.itemId, ...tombstone),
            env.DB.prepare(`
              INSERT INTO my_list (account_id, profile_id, item_id, item_json, added_at, updated_at_ms)
              SELECT ?, ?, ?, ?, CURRENT_TIMESTAMP, ?
              WHERE ${NO_TOMBSTONE}
              ON CONFLICT(account_id, profile_id, item_id) DO UPDATE SET
                item_json = CASE WHEN excluded.updated_at_ms >= COALESCE(updated_at_ms, 0) THEN excluded.item_json ELSE item_json END,
                updated_at_ms = MAX(COALESCE(updated_at_ms, 0), excluded.updated_at_ms)
            `).bind(accountId, pid, ml.itemId, itemJson, addedAtMs, ...tombstone),
          );
        }
      }

      // 3c. "J'aime" / "Je n'aime pas" (ADR 0040): one row per profile and title, the newest write wins,
      // a withdrawn opinion is a row with no value so it reaches the other screens too.
      if (Array.isArray(data.feedback)) {
        for (const fb of data.feedback.slice(0, MAX_FEEDBACK_PER_PUSH)) {
          const pid = normalizeProfileId(fb?.profileId);
          const titleId = typeof fb?.itemId === 'string' && fb.itemId.length <= 200 ? fb.itemId : null;
          const value = fb?.value === 'liked' || fb?.value === 'disliked' ? fb.value : null;
          if (!pid || !isLive(pid) || !titleId || typeof fb.updatedAtMs !== 'number') continue;
          if (fb.value != null && value == null) continue;
          const itemJson = typeof fb.item === 'string' ? fb.item : null;
          writes.push(env.DB.prepare(`
            INSERT INTO title_feedback (account_id, profile_id, title_id, value, item_json, updated_at_ms)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(account_id, profile_id, title_id) DO UPDATE SET
              value = excluded.value,
              item_json = COALESCE(excluded.item_json, item_json),
              updated_at_ms = excluded.updated_at_ms
            WHERE excluded.updated_at_ms > title_feedback.updated_at_ms
          `).bind(accountId, pid, titleId, value, itemJson, fb.updatedAtMs));
        }
      }

      // 4. Addons from older builds (canonical URLs only, no /manifest.json twins)
      if (Array.isArray(data.addons)) {
        const existingAddons = new Set(await canonicalizeAddons(env, accountId));
        let addonSlots = Math.max(0, MAX_EXTENSIONS_PER_ACCOUNT - existingAddons.size);
        for (const url of data.addons) {
          const clean = normalizeAddonUrl(url);
          if (!clean || existingAddons.has(clean)) continue;
          if (addonSlots <= 0) break;
          writes.push(env.DB.prepare(`
            INSERT INTO addons (account_id, manifest_url, installed_at)
            VALUES (?, ?, CURRENT_TIMESTAMP)
            ON CONFLICT(account_id, manifest_url) DO NOTHING
          `).bind(accountId, clean));
          existingAddons.add(clean);
          addonSlots -= 1;
        }
      }

      if (writes.length > 0) await env.DB.batch(writes);

      return json({
        success: true,
        timestamp: new Date().toISOString(),
        ...(skippedProfiles ? { skippedProfiles } : {}),
        ...(upgraded ? { token: upgraded.token } : {}),
      });
    }

    // MARK: - POST /api/auth/logout (revokes this device's session)
    if (url.pathname === '/api/auth/logout' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (session?.sessionId) {
        await env.DB.prepare('UPDATE sessions SET revoked_at_ms = ? WHERE id = ? AND revoked_at_ms IS NULL')
          .bind(Date.now(), session.sessionId)
          .run();
      }
      return json({ success: true });
    }

    // MARK: - POST /api/auth/delete-account (hard-delete account + cascaded cloud data)
    if (url.pathname === '/api/auth/delete-account' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      // Stop billing before the rows that name the subscription disappear with the account.
      if (!(await cancelStripeSubscription(env, session.accountId))) {
        return json({ error: 'Impossible de résilier l’abonnement web pour le moment : le compte n’a pas été supprimé. Réessayez.' }, 502);
      }
      await env.DB.prepare('DELETE FROM accounts WHERE id = ?').bind(session.accountId).run();
      return json({ success: true });
    }

    // MARK: - /api/billing/stripe/* (web checkout, customer portal, webhook — ADR 0030)
    if (url.pathname.startsWith('/api/billing/stripe/')) {
      const session = url.pathname.endsWith('/webhook') ? null : await authenticate(token, env, request);
      return handleStripeApi(request, env, url, session?.accountId ?? null);
    }

    // MARK: - POST /api/billing/apple/notifications (App Store Server Notifications V2)
    if (url.pathname === '/api/billing/apple/notifications' && request.method === 'POST') {
      return handleAppleNotification(request, env);
    }

    // MARK: - POST /api/account/addons/check (does this extension return links the TV can play?)
    if (url.pathname === '/api/account/addons/check' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      const { manifestUrl } = (await request.json().catch(() => ({}))) as any;
      const clean = normalizeAddonUrl(manifestUrl);
      // Only an extension of the account is called: this route is not a proxy to arbitrary hosts.
      if (!clean || !(await canonicalizeAddons(env, session.accountId)).includes(clean)) {
        return json({ error: 'Extension inconnue sur ce compte.' }, 404);
      }
      return json({ playback: await probeExtensionPlayback(clean) });
    }

    // MARK: - POST /api/events/<step> (an app reached a step of the launch funnel, ADR 0038 and 0056)
    if (url.pathname.startsWith('/api/events/') && request.method === 'POST') {
      const name = APP_EVENTS[url.pathname.slice('/api/events/'.length)];
      if (!name) return json({ error: 'Événement inconnu.' }, 404);
      // Signed-out apps report too, so there is no per-sender limit: an hourly ceiling for everyone bounds the damage.
      if (!(await appEventsAllowed(env))) return json({ recorded: false });
      const claims = token ? await authenticate(token, env, request) : null;
      const body = (await request.json().catch(() => ({}))) as any;
      const platform = body?.platform === 'tvos' || body?.platform === 'ios' ? body.platform : 'unknown';
      // A short anonymous reason ("url:-1009", "http:429"), only what that shape allows.
      const code = typeof body?.code === 'string' && /^[a-z0-9:_-]{1,24}$/.test(body.code) ? body.code : undefined;
      // The app's random install id (a UUID): one install counts once in the funnel (ADR 0058).
      const installId = typeof body?.installId === 'string' && /^[0-9a-f-]{36}$/i.test(body.installId) ? body.installId.toLowerCase() : undefined;
      await recordEvent(env, name, claims?.accountId ?? null, { platform, ...(code ? { code } : {}), ...(installId ? { installId } : {}) });
      return json({ recorded: true });
    }

    // MARK: - « Lire sur… » (ADR 0060)
    if (url.pathname === '/api/pulse' && request.method === 'GET') {
      const session = await authenticate(token, env, request);
      if (!session) return signedOutResponse(token, env);
      return pulse(env, session.accountId, session.sessionId ?? undefined, url.searchParams.get('cast') === '1');
    }

    if (url.pathname === '/api/cast' || url.pathname.startsWith('/api/cast/')) {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      if (url.pathname === '/api/cast' && request.method === 'POST') return sendCast(env, request, session.accountId, session.sessionId ?? undefined);
      if (url.pathname === '/api/cast/next' && request.method === 'GET') return nextCast(env, session.accountId, session.sessionId ?? undefined);
      if (url.pathname === '/api/cast/status' && request.method === 'GET') return castStatus(env, session.accountId, url.searchParams.get('id'));
      if (url.pathname === '/api/cast/result' && request.method === 'POST') return castResult(env, request, session.accountId, session.sessionId ?? undefined);
      return json({ error: 'Route introuvable' }, 404);
    }

    // MARK: - GET /api/episodes/<imdb id> (IMDb episode numbering, ADR 0079)
    if (url.pathname.startsWith('/api/episodes/') && request.method === 'GET') {
      return relayEpisodes(url);
    }

    // MARK: - GET /api/tmdb/* (catalog relay for the Samsung TV app, ADR 0059)
    if (url.pathname.startsWith('/api/tmdb/') && request.method === 'GET') {
      return proxyTmdb(env, url);
    }

    // MARK: - POST /api/reports (a bug, an idea or a crash report, signed in or not, ADR 0055)
    if (url.pathname === '/api/reports' && request.method === 'POST') {
      const claims = token ? await authenticate(token, env, request) : null;
      return submitReport(request, env, claims?.accountId ?? null);
    }

    // MARK: - POST /api/billing/apple (StoreKit 2 JWS → entitlements)
    if (url.pathname === '/api/billing/apple' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      const { signedTransaction } = (await request.json().catch(() => ({}))) as any;
      if (typeof signedTransaction !== 'string' || !signedTransaction.includes('.')) {
        return json({ error: 'Transaction StoreKit manquante.' }, 400);
      }
      let payload: any;
      try {
        payload = await verifyAppleTransaction(signedTransaction, await appleVerifyOptionsFor(env, session.accountId));
      } catch (error) {
        // The reason stays in the logs: a client only learns that Apple's signature did not check out.
        console.error(JSON.stringify({ apple: 'transaction_rejected', reason: error instanceof Error ? error.message : String(error) }));
        return json({ error: 'Transaction StoreKit non reconnue.' }, 400);
      }
      const outcome = await applyAppleTransaction(env, session.accountId, payload);
      if (outcome === 'unknown_product') return json({ error: `Produit inconnu: ${payload.productId || '?'}` }, 400);
      if (outcome === 'purchase_claimed') {
        return json({ error: 'Cet achat est déjà associé à un autre compte Plaid.', code: 'purchase_claimed' }, 409);
      }
      const productId: string = payload.productId;
      const updated = await accountPlan(env, session.accountId);
      return json({
        success: true,
        plan: updated.plan,
        limits: updated.limits,
        planExpiresAtMs: updated.expiresAtMs,
        productId,
      });
    }

    // MARK: - GET /api/devices (devices signed in to the account)
    if (url.pathname === '/api/devices' && request.method === 'GET') {
      const session = await authenticate(token, env, request);
      if (!session) return signedOutResponse(token, env);
      const upgraded = await upgradeLegacySession(env, session, request);
      const currentSessionId = upgraded?.sessionId ?? session.sessionId;
      const { plan, limits } = await accountPlan(env, session.accountId);
      const rows = await env.DB.prepare(
        `SELECT id, device_name, device_model, device_kind, display_name, created_at_ms, last_seen_at_ms, cast_seen_at_ms
         FROM sessions WHERE account_id = ? AND revoked_at_ms IS NULL ORDER BY last_seen_at_ms DESC`
      ).bind(session.accountId).all();
      const devices = rows.results.map((r: any) => {
        const rawName = cleanLabel(r.device_name, 'Appareil');
        const displayName = r.display_name ? cleanLabel(r.display_name, '') : null;
        const model = r.device_model ? cleanLabel(r.device_model, '') || null : null;
        // Heal rows corrupted by UTF-8 device headers misread as Latin-1.
        if (
          (r.device_model && model && model !== r.device_model) ||
          (r.device_name && rawName !== r.device_name) ||
          (r.display_name && displayName && displayName !== r.display_name)
        ) {
          void env.DB.prepare(
            `UPDATE sessions
             SET device_name = ?, display_name = CASE WHEN ? IS NOT NULL THEN ? ELSE display_name END,
                 device_model = CASE WHEN ? IS NOT NULL THEN ? ELSE device_model END
             WHERE id = ?`
          ).bind(rawName, displayName, displayName, model, model, r.id).run();
        }
        return {
          id: r.id,
          name: displayName || rawName,
          rawName,
          displayName,
          model,
          kind: inferSessionKind(r.device_kind, displayName || rawName, model),
          createdAtMs: r.created_at_ms,
          lastSeenAtMs: r.last_seen_at_ms,
          // Set only on screens whose Plaid can receive « Lire sur… » (ADR 0060).
          castSeenAtMs: r.cast_seen_at_ms ?? null,
          isCurrent: !!currentSessionId && r.id === currentSessionId,
        };
      });
      return json({
        plan,
        limits,
        devices,
        ...(upgraded ? { token: upgraded.token } : {}),
      });
    }

    // MARK: - POST /api/devices/revoke (signs one device out)
    if (url.pathname === '/api/devices/revoke' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      const { id } = (await request.json().catch(() => ({}))) as any;
      if (!id) return json({ error: 'Identifiant d\'appareil requis.' }, 400);
      const res = await env.DB.prepare(
        'UPDATE sessions SET revoked_at_ms = ? WHERE id = ? AND account_id = ? AND revoked_at_ms IS NULL'
      ).bind(Date.now(), id, session.accountId).run();
      if (res.meta.changes === 0) return json({ error: 'Appareil introuvable.' }, 404);
      return json({ success: true });
    }

    // MARK: - POST /api/devices/revoke-others (signs out every device but this one)
    if (url.pathname === '/api/devices/revoke-others' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      const res = await env.DB.prepare(
        'UPDATE sessions SET revoked_at_ms = ? WHERE account_id = ? AND id != ? AND revoked_at_ms IS NULL'
      ).bind(Date.now(), session.accountId, session.sessionId || '').run();
      return json({ success: true, revoked: res.meta.changes });
    }

    // MARK: - POST /api/devices/rename (Pro+)
    if (url.pathname === '/api/devices/rename' && request.method === 'POST') {
      const session = await authenticate(token, env, request);
      if (!session) return json({ error: 'Non authentifié' }, 401);
      const { limits, plan } = await accountPlan(env, session.accountId);
      if (!limits.canRenameDevices) {
        return json({ error: 'Le renommage d\'appareils est réservé à Pro et Ultra.', code: 'plan_required', plan, limits }, 402);
      }
      const { id, displayName } = (await request.json().catch(() => ({}))) as any;
      if (!id) return json({ error: 'Identifiant d\'appareil requis.' }, 400);
      const clean = typeof displayName === 'string' ? displayName.trim().slice(0, 32) : '';
      if (!clean) return json({ error: 'Nom d\'appareil requis (32 caractères max).' }, 400);
      const res = await env.DB.prepare(
        'UPDATE sessions SET display_name = ? WHERE id = ? AND account_id = ? AND revoked_at_ms IS NULL'
      ).bind(clean, id, session.accountId).run();
      if (res.meta.changes === 0) return json({ error: 'Appareil introuvable.' }, 404);
      return json({ success: true, id, displayName: clean });
    }

    return json({ error: 'Route introuvable' }, 404);
  },
};
