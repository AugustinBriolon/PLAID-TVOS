/**
 * Plaid's editorial notices (ADR 0076). The list is signed offline with the owner's Ed25519 key
 * (`scripts/editorial/publish.mjs`); this Worker only stores and serves it. It checks the signature on publish so a
 * stolen admin password cannot store a list the apps would refuse anyway, and refuses a list older than the one
 * stored, so an old list cannot be replayed to bring back a withdrawn notice. The apps verify again with the same
 * pinned key and enforce their own limits (no links, daytime, one a day, three a week).
 */
import { json } from './shared.ts';
import type { Env } from './shared.ts';

/** Raw Ed25519 public keys, base64: the same as `EditorialFeed.trustedKeys` in the apps. */
export const EDITORIAL_KEYS = ['E2ChhRFxtNgdlVTcMjV7ATS/xXWfeZQ/FI3z8YQsmv8='];
const MAX_BYTES = 32 * 1024;
const MAX_NOTICES = 20;

function fromBase64(text: unknown): Uint8Array | null {
  if (typeof text !== 'string' || text.length > MAX_BYTES * 2) return null;
  try { return Uint8Array.from(atob(text), (c) => c.charCodeAt(0)); } catch { return null; }
}

export async function signedBy(payload: Uint8Array, signature: Uint8Array, keys = EDITORIAL_KEYS): Promise<boolean> {
  for (const key of keys) {
    const raw = fromBase64(key);
    if (!raw) continue;
    const publicKey = await crypto.subtle.importKey('raw', raw, { name: 'Ed25519' }, false, ['verify']);
    if (await crypto.subtle.verify({ name: 'Ed25519' }, publicKey, signature, payload)) return true;
  }
  return false;
}

/** Public, no account: every app reads the same list, so nothing about the viewer is sent or kept. */
export async function serveEditorial(env: Env): Promise<Response> {
  const row = (await env.DB.prepare('SELECT payload, signature FROM editorial_feed WHERE id = 1').first()) as any;
  if (!row) return new Response(null, { status: 204 });
  return new Response(JSON.stringify({ payload: row.payload, signature: row.signature }), {
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=300' },
  });
}

/** Admin: stores a signed list (`POST`), or shows the stored one decoded (`GET`). */
export async function handleEditorialAdmin(env: Env, route: string, body: any, keys = EDITORIAL_KEYS): Promise<Response> {
  if (route === 'GET /api/admin/editorial') {
    const row = (await env.DB.prepare('SELECT payload, updated_at_ms FROM editorial_feed WHERE id = 1').first()) as any;
    return json(row ? { ...JSON.parse(new TextDecoder().decode(fromBase64(row.payload)!)), updatedAtMs: row.updated_at_ms } : { notices: [] });
  }
  const payload = fromBase64(body?.payload);
  const signature = fromBase64(body?.signature);
  if (!payload || !signature || payload.length > MAX_BYTES) return json({ error: 'Liste signée attendue.' }, 400);
  if (!(await signedBy(payload, signature, keys))) {
    console.log(JSON.stringify({ audit: 'admin', action: 'editorial_bad_signature', atMs: Date.now() }));
    return json({ error: 'Signature invalide : publiez avec scripts/editorial/publish.mjs.' }, 403);
  }
  let content: any;
  try { content = JSON.parse(new TextDecoder().decode(payload)); } catch { return json({ error: 'Liste illisible.' }, 400); }
  if (content?.version !== 1 || !Number.isSafeInteger(content.issuedAt) || !Array.isArray(content.notices) || content.notices.length > MAX_NOTICES) {
    return json({ error: 'Liste invalide.' }, 400);
  }
  const stored = (await env.DB.prepare('SELECT issued_at_ms FROM editorial_feed WHERE id = 1').first()) as any;
  if (stored && content.issuedAt <= stored.issued_at_ms) return json({ error: 'Liste plus ancienne que celle publiée.' }, 409);
  await env.DB.prepare(
    'INSERT INTO editorial_feed (id, payload, signature, issued_at_ms, updated_at_ms) VALUES (1, ?, ?, ?, ?) ' +
    'ON CONFLICT(id) DO UPDATE SET payload = excluded.payload, signature = excluded.signature, issued_at_ms = excluded.issued_at_ms, updated_at_ms = excluded.updated_at_ms'
  ).bind(body.payload, body.signature, content.issuedAt, Date.now()).run();
  console.log(JSON.stringify({ audit: 'admin', action: 'editorial_publish', notices: content.notices.length, issuedAt: content.issuedAt, atMs: Date.now() }));
  return json({ ok: true, notices: content.notices.length, issuedAt: content.issuedAt });
}
