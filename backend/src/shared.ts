/**
 * Primitives shared by the account API (`index.ts`) and the admin API (`admin.ts`).
 */

export interface Env {
  DB: D1Database;
  JWT_SECRET: string;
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
  /** Incoming-webhook URL of the owner's chat (Telegram bot, Discord, Slack). Unset: no alert is sent. */
  ALERT_WEBHOOK_URL?: string;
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

// Helpers crypto natifs Web Crypto (compatibles Cloudflare Workers sans dépendance lourde)
const PBKDF2_ITERATIONS = 100_000;
const toHex = (bytes: Uint8Array) => Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
const fromHex = (hex: string) => new Uint8Array((hex.match(/../g) || []).map((h) => parseInt(h, 16)));

async function pbkdf2(password: string, salt: Uint8Array, iterations: number): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, key, 256);
  return new Uint8Array(bits);
}

/** `pbkdf2$<iterations>$<saltHex>$<hashHex>` with a random salt per password. */
export async function hashPassword(password: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  return `pbkdf2$${PBKDF2_ITERATIONS}$${toHex(salt)}$${toHex(await pbkdf2(password, salt, PBKDF2_ITERATIONS))}`;
}

/** Constant-time check of a password against a stored `hashPassword` value. */
export async function verifyPassword(password: string, stored: unknown): Promise<boolean> {
  const parts = typeof stored === 'string' ? stored.split('$') : [];
  if (parts.length !== 4 || parts[0] !== 'pbkdf2') return false;
  const iterations = Number(parts[1]);
  if (!Number.isInteger(iterations) || iterations < 1) return false;
  const expected = fromHex(parts[3]);
  const actual = await pbkdf2(password, fromHex(parts[2]), iterations);
  if (actual.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < actual.length; i += 1) diff |= actual[i] ^ expected[i];
  return diff === 0;
}

async function hmacKey(secret: string, usage: 'sign' | 'verify'): Promise<CryptoKey> {
  return crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, [usage]);
}

/** Signs `payload` as `base64(json).base64(hmac)`; the caller sets `exp` (seconds). */
export async function signToken(payload: object, secret: string): Promise<string> {
  const str = btoa(JSON.stringify(payload));
  const signature = await crypto.subtle.sign('HMAC', await hmacKey(secret, 'sign'), new TextEncoder().encode(str));
  return `${str}.${btoa(String.fromCharCode(...new Uint8Array(signature)))}`;
}

/** Returns the payload of a correctly signed, unexpired token, else null. */
export async function readToken(token: string, secret: string): Promise<any | null> {
  try {
    const [payloadStr, sigStr] = token.split('.');
    if (!payloadStr || !sigStr) return null;
    const sigBytes = Uint8Array.from(atob(sigStr), (c) => c.charCodeAt(0));
    const valid = await crypto.subtle.verify('HMAC', await hmacKey(secret, 'verify'), sigBytes, new TextEncoder().encode(payloadStr));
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
