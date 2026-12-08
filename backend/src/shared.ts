/**
 * Primitives shared by the account API (`index.ts`) and the admin API (`admin.ts`).
 */

export interface Env {
  DB: D1Database;
  JWT_SECRET: string;
  /** Set with `wrangler secret put PASSWORD_PEPPER`. Losing it invalidates every peppered password (ADR 0051). */
  PASSWORD_PEPPER: string;
  /** Set with `wrangler secret put ADMIN_PASSWORD`. Unset disables the admin console. */
  ADMIN_PASSWORD?: string;
  /** Stripe secret key (`sk_test_…` / `sk_live_…`). Unset disables web checkout. */
  STRIPE_SECRET_KEY?: string;
  /** Signing secret of the Stripe webhook endpoint (`whsec_…`). */
  STRIPE_WEBHOOK_SECRET?: string;
  /** Test hook: SHA-256 (hex) of the trusted StoreKit root. Unset in production: Apple Root CA - G3 is pinned in code. */
  APPLE_ROOT_CA_SHA256?: string;
  /** Set to `1` at public launch: StoreKit `Sandbox` purchases (TestFlight, App Review) stop unlocking plans. */
  APPLE_REJECT_SANDBOX?: string;
  /** With the launch switch on, comma-separated account e-mails whose Sandbox purchases stay accepted (besides App Review's). */
  APPLE_SANDBOX_EMAILS?: string;
  /** Incoming-webhook URL of the owner's chat (Telegram bot, Discord, Slack). Unset: no alert is sent. */
  ALERT_WEBHOOK_URL?: string;
  /** Cloudflare Turnstile widget of the support form (ADR 0058). Both unset: the form works without the check. */
  TURNSTILE_SITE_KEY?: string;
  TURNSTILE_SECRET?: string;
  /** TMDB v3 key, used only by the Samsung TV app's catalog relay (ADR 0059). */
  TMDB_API_KEY?: string;
}

export const MIN_PASSWORD_LENGTH = 6;

export function json(data: any, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json',
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Device-Name, X-Device-Model',
    },
  });
}

export async function sha256(text: string): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)));
}

const encoder = new TextEncoder();

// A Workers Free invocation gets 10 ms of CPU; 100k iterations cost 80-150 ms there (ADR 0051).
// The secret pepper keeps a D1-only leak uncrackable, which is what makes 5k iterations acceptable.
const PBKDF2_ITERATIONS = 5_000;
const PEPPERED_SCHEME = 'pbkdf2p';
/** Unpeppered 100k-iteration hashes from before ADR 0051: still verified, replaced at the next login. */
const LEGACY_SCHEME = 'pbkdf2';
const toHex = (bytes: Uint8Array) => Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
const fromHex = (hex: string) => new Uint8Array((hex.match(/../g) || []).map((h) => parseInt(h, 16)));

// Imported once per isolate: importKey otherwise costs CPU on every request.
const hmacKeys = new Map<string, Promise<CryptoKey>>();
function hmacKey(secret: string): Promise<CryptoKey> {
  if (!secret) throw new Error('missing HMAC secret');
  let key = hmacKeys.get(secret);
  if (!key) {
    key = crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);
    hmacKeys.set(secret, key);
  }
  return key;
}

async function peppered(password: string, pepper: string): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.sign('HMAC', await hmacKey(pepper), encoder.encode(password)));
}

async function pbkdf2(material: Uint8Array, salt: Uint8Array, iterations: number): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey('raw', material, 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, key, 256);
  return new Uint8Array(bits);
}

/** `pbkdf2p$<iterations>$<saltHex>$<hashHex>`: PBKDF2 of HMAC(pepper, password), random salt per password. */
export async function hashPassword(password: string, pepper: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const hash = await pbkdf2(await peppered(password, pepper), salt, PBKDF2_ITERATIONS);
  return `${PEPPERED_SCHEME}$${PBKDF2_ITERATIONS}$${toHex(salt)}$${toHex(hash)}`;
}

/** Constant-time check of a password against a stored `hashPassword` (or legacy) value. */
export async function verifyPassword(password: string, stored: unknown, pepper: string): Promise<boolean> {
  const parts = typeof stored === 'string' ? stored.split('$') : [];
  if (parts.length !== 4 || (parts[0] !== PEPPERED_SCHEME && parts[0] !== LEGACY_SCHEME)) return false;
  const iterations = Number(parts[1]);
  if (!Number.isInteger(iterations) || iterations < 1) return false;
  const material = parts[0] === PEPPERED_SCHEME ? await peppered(password, pepper) : encoder.encode(password);
  const expected = fromHex(parts[3]);
  const actual = await pbkdf2(material, fromHex(parts[2]), iterations);
  if (actual.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < actual.length; i += 1) diff |= actual[i] ^ expected[i];
  return diff === 0;
}

/** True for hashes `verifyPassword` accepts but `hashPassword` no longer writes. */
export function needsRehash(stored: unknown): boolean {
  return typeof stored === 'string' && stored.startsWith(`${LEGACY_SCHEME}$`);
}

/** Signs `payload` as `base64(json).base64(hmac)`; the caller sets `exp` (seconds). */
export async function signToken(payload: object, secret: string): Promise<string> {
  const str = btoa(JSON.stringify(payload));
  const signature = await crypto.subtle.sign('HMAC', await hmacKey(secret), encoder.encode(str));
  return `${str}.${btoa(String.fromCharCode(...new Uint8Array(signature)))}`;
}

/** Returns the payload of a correctly signed, unexpired token, else null. */
export async function readToken(token: string, secret: string): Promise<any | null> {
  try {
    const [payloadStr, sigStr] = token.split('.');
    if (!payloadStr || !sigStr) return null;
    const sigBytes = Uint8Array.from(atob(sigStr), (c) => c.charCodeAt(0));
    const valid = await crypto.subtle.verify('HMAC', await hmacKey(secret), sigBytes, encoder.encode(payloadStr));
    if (!valid) return null;
    const payload = JSON.parse(atob(payloadStr));
    if (payload.exp < Math.floor(Date.now() / 1000)) return null;
    return payload;
  } catch {
    return null;
  }
}

export type PlaidPlan = 'free' | 'pro' | 'ultra';
export type SessionKind = 'tv' | 'browser';

export interface PlanLimits {
  maxProfiles: number;
  /** Apple devices: Apple TV, iPhone, iPad (the apps open "tv" sessions). `null`: no limit shown. */
  maxTVSessions: number | null;
  /** The account website. `null`: no limit shown. */
  maxBrowserSessions: number | null;
  cloudSync: boolean;
  canRenameDevices: boolean;
}

/** Recover browser sessions created before device_kind existed (null → wrongly shown as TV). */
export function inferSessionKind(kind: unknown, name: unknown, model: unknown): SessionKind {
  const k = typeof kind === 'string' ? kind.toLowerCase() : '';
  if (k === 'browser' || k === 'tv') return k;
  const blob = `${name || ''} ${model || ''}`.toLowerCase();
  if (
    blob.includes('navigateur') ||
    blob.includes('browser') ||
    blob.includes('mac') ||
    blob.includes('windows') ||
    blob.includes('android') ||
    blob.includes('iphone') ||
    blob.includes('ipad') ||
    /\bpc\b/.test(blob)
  ) {
    return 'browser';
  }
  return 'tv';
}

/** Silent anti-abuse ceiling; extensions are not a plan feature (ADR 0028). */
export const MAX_EXTENSIONS_PER_ACCOUNT = 50;

/** Silent anti-abuse ceiling behind "illimité": stops one account from being resold to many households. */
export const DEVICE_FAIR_USE_CAP = 50;

/**
 * Plans (ADR 0036). Profiles are what keeps a plan to one household; devices cost Plaid nothing, so they are
 * generous: the website is never limited, Free gets one Apple device of any kind, Ultra has no limit.
 */
export function limitsFor(plan: PlaidPlan): PlanLimits {
  switch (plan) {
    case 'pro':
      return { maxProfiles: 3, maxTVSessions: 3, maxBrowserSessions: null, cloudSync: true, canRenameDevices: true };
    case 'ultra':
      return { maxProfiles: 6, maxTVSessions: null, maxBrowserSessions: null, cloudSync: true, canRenameDevices: true };
    default:
      return { maxProfiles: 1, maxTVSessions: 1, maxBrowserSessions: null, cloudSync: false, canRenameDevices: false };
  }
}

export function parsePlan(value: unknown): PlaidPlan {
  return value === 'pro' || value === 'ultra' ? value : 'free';
}

/** The stored plan falls back to Free once its expiry has passed. */
export function effectivePlan(plan: unknown, expiresAtMs: unknown, now = Date.now()): PlaidPlan {
  const expired = typeof expiresAtMs === 'number' && expiresAtMs > 0 && expiresAtMs < now;
  return expired ? 'free' : parsePlan(plan);
}

/**
 * HTTP headers are Latin-1 byte strings. A UTF-8 "é" (C3 A9) arrives as "Ã©".
 * Clients may also percent-encode UTF-8 (`%C3%A9`) so accents survive the hop.
 */
function repairUtf8Mojibake(text: string): string {
  let out = text
    .replace(/g\uFFFDn\uFFFDration/gi, 'génération')
    .replace(/G\uFFFDn\uFFFDration/gi, 'Génération')
    .replace(/S\uFFFDjour/g, 'Séjour')
    .replace(/s\uFFFDjour/g, 'séjour');
  if (!/[ÃÂâðÅ]/.test(out)) return out;
  try {
    const bytes = Uint8Array.from(out, (ch) => ch.charCodeAt(0) & 0xff);
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    return out
      .replace(/gÃ©nÃ©ration/g, 'génération')
      .replace(/GÃ©nÃ©ration/g, 'Génération')
      .replace(/SÃ©jour/g, 'Séjour');
  }
}

/** Trims, decodes header-safe encoding, repairs mojibake, and caps length. */
export function cleanLabel(value: unknown, fallback = ''): string {
  let text = typeof value === 'string' ? value.trim() : '';
  if (!text) return fallback;
  if (/%[0-9A-Fa-f]{2}/.test(text)) {
    try {
      text = decodeURIComponent(text.replace(/\+/g, '%20'));
    } catch {
      /* keep raw */
    }
  }
  text = repairUtf8Mojibake(text).trim();
  return text.slice(0, 60) || fallback;
}

/** Web uses lowercase UUIDs; tvOS `uuidString` is uppercase. D1 UNIQUE is case-sensitive → duplicates. */
export function normalizeProfileId(id: unknown): string | null {
  if (typeof id !== 'string') return null;
  const trimmed = id.trim();
  if (!/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(trimmed)) {
    return null;
  }
  return trimmed.toLowerCase();
}

/** Public domain since ADR 0077; builds from before it call LEGACY_HOST, which stays live for them. */
export const PUBLIC_HOST = 'plaidtv.com';
export const PUBLIC_ORIGIN = `https://${PUBLIC_HOST}`;
export const LEGACY_HOST = 'plaid-tv.pages.dev';
/** The account portal and the admin console live on their own host; plaidtv.com is the product page (ADR 0081). */
export const APP_ORIGIN = 'https://app.plaidtv.com';

/** Where links into the portal (pairing QR, Stripe returns) point: its own host, or the host in use on a preview or test. */
export function portalOrigin(url: URL): string {
  return [PUBLIC_HOST, `www.${PUBLIC_HOST}`, LEGACY_HOST].includes(url.hostname) ? APP_ORIGIN : url.origin;
}
