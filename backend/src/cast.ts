/**
 * « Lire sur… » (ADR 0060): a phone hands what it plays to another Plaid screen of the same account, which picks
 * it up while its app is open. AirPlay and Chromecast cannot play the household's files (all Matroska), Plaid's
 * own player can.
 */
import { json } from './shared.ts';
import type { Env } from './shared.ts';

/** A request not picked up within this delay is dropped: a TV opened later must not start a film by surprise. */
export const CAST_LIFETIME_MS = 2 * 60 * 1000;
const CAST_RETENTION_MS = 60 * 60 * 1000;
const MAX_PAYLOAD = 20_000;

/** POST /api/cast { targetId, payload } */
export async function sendCast(env: Env, request: Request, accountId: string, sessionId: string | undefined, now = Date.now()): Promise<Response> {
  const body = (await request.json().catch(() => ({}))) as any;
  const targetId = typeof body?.targetId === 'string' ? body.targetId : '';
  const payload = body?.payload;
  if (!targetId || targetId === sessionId) return json({ error: 'Choisissez un autre écran.' }, 400);
  if (!payload || typeof payload !== 'object') return json({ error: 'Rien à lire.' }, 400);
  const text = JSON.stringify(payload);
  if (text.length > MAX_PAYLOAD) return json({ error: 'Demande trop volumineuse.' }, 413);
  const target: any = await env.DB.prepare(
    'SELECT id FROM sessions WHERE id = ? AND account_id = ? AND revoked_at_ms IS NULL'
  ).bind(targetId, accountId).first();
  if (!target) return json({ error: 'Écran introuvable sur ce compte.' }, 404);
  const id = crypto.randomUUID();
  await env.DB.batch([
    // One pending request per screen: the newest wins.
    env.DB.prepare('DELETE FROM cast_requests WHERE target_session_id = ? AND delivered_at_ms IS NULL').bind(targetId),
    // Nothing reads a request after its two minutes: an hour later it goes, whoever sent it (there is no scheduled
    // clean-up, so the table only grew).
    env.DB.prepare('DELETE FROM cast_requests WHERE created_at_ms < ?').bind(now - CAST_RETENTION_MS),
    env.DB.prepare('INSERT INTO cast_requests (id, account_id, target_session_id, payload, created_at_ms) VALUES (?, ?, ?, ?, ?)')
      .bind(id, accountId, targetId, text, now),
  ]);
  return json({ id });
}

/** How often a receiving screen's « seen » time is written: one write a minute per open screen, not one per poll. */
export const CAST_SEEN_RESOLUTION_MS = 60_000;

/** The calling screen's pending request, handed over once; also marks the screen as able to receive, and open. */
async function takeCast(env: Env, accountId: string, sessionId: string | undefined, now: number): Promise<Record<string, unknown> | null> {
  if (!sessionId) return null;
  const [, pending] = await env.DB.batch([
    env.DB.prepare('UPDATE sessions SET cast_seen_at_ms = ? WHERE id = ? AND (cast_seen_at_ms IS NULL OR cast_seen_at_ms < ?)')
      .bind(now, sessionId, now - CAST_SEEN_RESOLUTION_MS),
    env.DB.prepare(
      `SELECT id, payload FROM cast_requests
       WHERE target_session_id = ? AND account_id = ? AND delivered_at_ms IS NULL AND created_at_ms >= ?
       ORDER BY created_at_ms DESC LIMIT 1`
    ).bind(sessionId, accountId, now - CAST_LIFETIME_MS),
  ]);
  const row: any = pending.results?.[0];
  if (!row) return null;
  // Handed over: the payload (it can hold a link with a provider key) is dropped, the row stays for the status.
  const taken = await env.DB.prepare("UPDATE cast_requests SET delivered_at_ms = ?, payload = '{}' WHERE id = ? AND delivered_at_ms IS NULL")
    .bind(now, row.id).run();
  if (!taken.meta.changes) return null;
  return { id: row.id, ...JSON.parse(row.payload) };
}

/** GET /api/cast/next (builds before the pulse): the calling screen's pending request. */
export async function nextCast(env: Env, accountId: string, sessionId: string | undefined, now = Date.now()): Promise<Response> {
  return json({ request: await takeCast(env, accountId, sessionId, now) });
}

/**
 * GET /api/pulse[?cast=1] (ADR 0063): the one request an open app repeats. `stamp` changes when the plan or an
 * extension list changes, so the app reloads its account only then instead of every minute; with `cast=1` the
 * screen also picks up a « Lire sur… » request.
 */
export async function pulse(env: Env, accountId: string, sessionId: string | undefined, wantsCast: boolean, now = Date.now()): Promise<Response> {
  const state: any = await env.DB.prepare(
    `SELECT IFNULL((SELECT plan || ':' || IFNULL(plan_expires_at_ms, '') FROM accounts WHERE id = ?1), '')
       || '|' || IFNULL((SELECT group_concat(manifest_url, ',') FROM (SELECT manifest_url FROM addons WHERE account_id = ?1 ORDER BY manifest_url)), '')
       || '|' || IFNULL((SELECT group_concat(profile_id || ' ' || manifest_url, ',') FROM (SELECT profile_id, manifest_url FROM profile_addons WHERE account_id = ?1 ORDER BY profile_id, manifest_url)), '')
       AS state`
  ).bind(accountId).first();
  return json({
    stamp: fingerprint(String(state?.state ?? '')),
    request: wantsCast ? await takeCast(env, accountId, sessionId, now) : null,
  });
}

/** FNV-1a: short, cheap, and keeps the extension addresses (they embed provider keys) out of the answer. */
function fingerprint(text: string): string {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i += 1) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return (hash >>> 0).toString(16);
}

/**
 * GET /api/cast/status?id=: whether the screen picked the request up, so the phone can say so. `status` keeps its
 * meaning for shipped phones (`playing` = picked up); `outcome` (ADR 0084) says whether playback really started.
 */
export async function castStatus(env: Env, accountId: string, id: string | null, now = Date.now()): Promise<Response> {
  const row: any = await env.DB.prepare(
    'SELECT created_at_ms, delivered_at_ms, outcome, outcome_message FROM cast_requests WHERE id = ? AND account_id = ?'
  ).bind(id ?? '', accountId).first();
  if (!row) return json({ status: 'unknown' });
  if (row.delivered_at_ms) return json({ status: 'playing', outcome: row.outcome ?? null, message: row.outcome_message ?? null });
  return json({ status: now - row.created_at_ms > CAST_LIFETIME_MS ? 'expired' : 'waiting' });
}

const MAX_OUTCOME_MESSAGE = 300;

/** POST /api/cast/result { id, outcome: 'started' | 'failed', message? } (ADR 0084): only the screen that took it, once. */
export async function castResult(env: Env, request: Request, accountId: string, sessionId: string | undefined): Promise<Response> {
  const body = (await request.json().catch(() => ({}))) as any;
  const id = typeof body?.id === 'string' ? body.id : '';
  const outcome = body?.outcome;
  if (!id || (outcome !== 'started' && outcome !== 'failed')) return json({ error: 'Résultat invalide.' }, 400);
  const message = outcome === 'failed' && typeof body?.message === 'string' ? body.message.slice(0, MAX_OUTCOME_MESSAGE) : null;
  const saved = await env.DB.prepare(
    `UPDATE cast_requests SET outcome = ?, outcome_message = ?
     WHERE id = ? AND account_id = ? AND target_session_id = ? AND delivered_at_ms IS NOT NULL AND outcome IS NULL`
  ).bind(outcome, message, id, accountId, sessionId ?? '').run();
  return json({ ok: saved.meta.changes > 0 });
}
