/**
 * « Lire sur… » (ADR 0060): a phone hands what it plays to another Plaid screen of the same account, which picks
 * it up while its app is open. AirPlay and Chromecast cannot play the household's files (all Matroska), Plaid's
 * own player can.
 */
import { json } from './shared.ts';
import type { Env } from './shared.ts';

/** A request not picked up within this delay is dropped: a TV opened later must not start a film by surprise. */
export const CAST_LIFETIME_MS = 2 * 60 * 1000;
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
    env.DB.prepare('INSERT INTO cast_requests (id, account_id, target_session_id, payload, created_at_ms) VALUES (?, ?, ?, ?, ?)')
      .bind(id, accountId, targetId, text, now),
  ]);
  return json({ id });
}

/** GET /api/cast/next: the calling screen's pending request, handed over once. */
export async function nextCast(env: Env, accountId: string, sessionId: string | undefined, now = Date.now()): Promise<Response> {
  if (!sessionId) return json({ request: null });
  // Marks this screen as able to receive, and open now; written at most every 20 seconds.
  await env.DB.prepare('UPDATE sessions SET cast_seen_at_ms = ? WHERE id = ? AND (cast_seen_at_ms IS NULL OR cast_seen_at_ms < ?)')
    .bind(now, sessionId, now - 20_000).run();
  const row: any = await env.DB.prepare(
    `SELECT id, payload FROM cast_requests
     WHERE target_session_id = ? AND account_id = ? AND delivered_at_ms IS NULL AND created_at_ms >= ?
     ORDER BY created_at_ms DESC LIMIT 1`
  ).bind(sessionId, accountId, now - CAST_LIFETIME_MS).first();
  if (!row) return json({ request: null });
  const taken = await env.DB.prepare('UPDATE cast_requests SET delivered_at_ms = ? WHERE id = ? AND delivered_at_ms IS NULL')
    .bind(now, row.id).run();
  if (!taken.meta.changes) return json({ request: null });
  return json({ request: { id: row.id, ...JSON.parse(row.payload) } });
}

/** GET /api/cast/status?id=: whether the screen picked the request up, so the phone can say so. */
export async function castStatus(env: Env, accountId: string, id: string | null, now = Date.now()): Promise<Response> {
  const row: any = await env.DB.prepare('SELECT created_at_ms, delivered_at_ms FROM cast_requests WHERE id = ? AND account_id = ?')
    .bind(id ?? '', accountId).first();
  if (!row) return json({ status: 'unknown' });
  if (row.delivered_at_ms) return json({ status: 'playing' });
  return json({ status: now - row.created_at_ms > CAST_LIFETIME_MS ? 'expired' : 'waiting' });
}
