/**
 * Bug reports, ideas and crash reports (ADR 0055): stored in D1, announced in the owner's chat, listed in the admin.
 * Anyone can send one, signed in or not, so each sender is rate limited.
 */
import { json } from './shared.ts';
import type { Env } from './shared.ts';
import { alertOwner } from './alerts.ts';
import { noteCapReached } from './metrics.ts';

export type ReportKind = 'bug' | 'idea' | 'crash';
const KINDS: ReportKind[] = ['bug', 'idea', 'crash'];
const STATUSES = ['new', 'doing', 'done'];

const MAX_MESSAGE = 2000;
const MAX_FIELD = 80;
const MAX_FRAMES = 20;
const MAX_FRAME = 200;
/** Written reports per sender and hour; crash reports (sent by the app itself) per sender and day. */
const WRITTEN_PER_HOUR = 5;
const CRASHES_PER_DAY = 10;
const HOUR_MS = 3_600_000;
const ADMIN_LIST_LIMIT = 200;
/** Anonymous reports a day without a Turnstile check, all senders together: a flood from many addresses stops here,
 * and so do its chat alerts. Signed-in senders and checked visitors are only held to their own hourly limit. */
const ANONYMOUS_REPORTS_PER_DAY = 300;
const TURNSTILE_VERIFY = 'https://challenges.cloudflare.com/turnstile/v0/siteverify';
const TURNSTILE_TIMEOUT_MS = 4000;

/** Whether Cloudflare confirms the support form's Turnstile token. Cloudflare unreachable counts as not confirmed. */
export async function turnstilePassed(env: Env, token: string, ip: string): Promise<boolean> {
  try {
    const answer = await fetch(TURNSTILE_VERIFY, {
      method: 'POST',
      body: new URLSearchParams({ secret: env.TURNSTILE_SECRET!, response: token, remoteip: ip }),
      signal: AbortSignal.timeout(TURNSTILE_TIMEOUT_MS),
    });
    return ((await answer.json()) as any)?.success === true;
  } catch (error) {
    console.error(JSON.stringify({ turnstile: 'verify_failed', error: String(error) }));
    return false;
  }
}

const TITLES: Record<ReportKind, string> = {
  bug: '🐞 Plaid · Problème signalé',
  idea: '💡 Plaid · Idée proposée',
  crash: '💥 Plaid · Plantage',
};

const text = (value: unknown, max: number): string => (typeof value === 'string' ? value.trim().slice(0, max) : '');

async function hashed(value: string, secret: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${secret}:${value}`));
  return [...new Uint8Array(digest)].slice(0, 12).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function clientAddress(request: Request): string {
  return request.headers.get('CF-Connecting-IP') || request.headers.get('X-Forwarded-For')?.split(',')[0]?.trim() || 'unknown';
}

function escapeHTML(value: string): string {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

/** The chat message: what was sent and from where. Never the sender's e-mail address. */
export function reportMessage(kind: ReportKind, message: string, detail: Record<string, unknown>): { html: string; plain: string } {
  const origin = [detail.platform, detail.appVersion, detail.device, detail.os].filter(Boolean).join(' · ');
  const body = message.length > 400 ? `${message.slice(0, 400)}…` : message;
  return {
    html: `<b>${escapeHTML(TITLES[kind])}</b>\n${escapeHTML(body)}${origin ? `\n<i>${escapeHTML(origin)}</i>` : ''}`,
    plain: `${TITLES[kind]}\n${body}${origin ? `\n${origin}` : ''}`,
  };
}

/** POST /api/reports. `accountId` is the signed-in sender, if any. */
export async function submitReport(request: Request, env: Env, accountId: string | null, now = Date.now()): Promise<Response> {
  const body = (await request.json().catch(() => ({}))) as any;
  const kind = KINDS.find((k) => k === body?.kind);
  const message = text(body?.message, MAX_MESSAGE);
  if (!kind) return json({ error: 'Type de signalement inconnu.' }, 400);
  if (!message) return json({ error: 'Écrivez quelques mots avant d’envoyer.' }, 400);

  const sender = accountId ?? `ip:${await hashed(clientAddress(request), env.JWT_SECRET)}`;
  const crash = kind === 'crash';
  const sent: any = await env.DB.prepare(
    `SELECT COUNT(*) AS n FROM reports WHERE sender = ? AND at_ms >= ? AND (kind = 'crash') = ?`
  ).bind(sender, now - (crash ? 24 * HOUR_MS : HOUR_MS), crash ? 1 : 0).first();
  if (Number(sent?.n ?? 0) >= (crash ? CRASHES_PER_DAY : WRITTEN_PER_HOUR)) {
    return json({ error: 'Trop d’envois pour le moment. Réessayez dans une heure.' }, 429);
  }

  // The support form's hidden field: a person never fills it, a form-filling robot does. Answer as if it worked.
  if (text(body?.website, 1)) return json({ recorded: true });
  // The web form proves a person with Turnstile once the widget is set up (ADR 0058); the apps cannot show it.
  let checked = false;
  if (env.TURNSTILE_SECRET && body?.platform === 'web') {
    const token = text(body?.turnstileToken, 2048);
    if (!token || !(await turnstilePassed(env, token, clientAddress(request)))) {
      return json({ error: 'La vérification anti-robot a échoué. Rechargez la page et réessayez.' }, 403);
    }
    checked = true;
  }
  if (!accountId && !checked) {
    const today: any = await env.DB.prepare(
      "SELECT COUNT(*) AS n FROM reports WHERE at_ms >= ? AND account_id IS NULL AND IFNULL(json_extract(detail, '$.checked'), 0) = 0"
    ).bind(now - 24 * HOUR_MS).first();
    if (Number(today?.n ?? 0) >= ANONYMOUS_REPORTS_PER_DAY) {
      await noteCapReached(env, 'reports', 24 * HOUR_MS, now);
      return json({ error: 'Trop de messages anonymes reçus aujourd’hui. Connectez-vous pour écrire, ou réessayez demain.' }, 429);
    }
  }

  const detail: Record<string, unknown> = {};
  for (const key of ['platform', 'appVersion', 'device', 'os']) {
    const value = text(body?.[key], MAX_FIELD);
    if (value) detail[key] = value;
  }
  if (checked) detail.checked = 1;
  if (crash && Array.isArray(body?.frames)) {
    detail.frames = body.frames.slice(0, MAX_FRAMES).map((f: unknown) => text(f, MAX_FRAME)).filter(Boolean);
  }
  const wantsReply = !crash && body?.wantsReply === true;
  // A signed-in sender is answered at the account's address; only a signed-out one types an address.
  const contact = wantsReply && !accountId ? text(body?.contact, 254) : '';
  if (wantsReply && !accountId && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(contact)) {
    return json({ error: 'Indiquez une adresse e-mail valide pour recevoir une réponse.' }, 400);
  }

  await env.DB.prepare(
    'INSERT INTO reports (kind, message, detail, account_id, contact, wants_reply, sender, at_ms) VALUES (?, ?, ?, ?, ?, ?, ?, ?)'
  ).bind(kind, message, JSON.stringify(detail), accountId, contact || null, wantsReply ? 1 : 0, sender, now).run();
  await alertOwner(env, reportMessage(kind, message, detail));
  return json({ recorded: true });
}

/** GET /api/admin/reports: the latest reports, the reply address only where one was asked for. */
export async function listReports(env: Env, kind: string | null): Promise<Response> {
  const filter = KINDS.find((k) => k === kind) ?? '';
  const rows = await env.DB.prepare(
    `SELECT r.id, r.kind, r.message, r.detail, r.status, r.at_ms, r.wants_reply, r.replied, r.account_id,
       CASE WHEN r.wants_reply = 1 THEN COALESCE(a.email, r.contact) END AS reply_to
     FROM reports r LEFT JOIN accounts a ON a.id = r.account_id
     WHERE ? = '' OR r.kind = ?
     ORDER BY r.at_ms DESC LIMIT ${ADMIN_LIST_LIMIT}`
  ).bind(filter, filter).all();
  return json({
    reports: (rows.results as any[]).map((r) => ({
      id: r.id, kind: r.kind, message: r.message, detail: JSON.parse(r.detail || '{}'), status: r.status,
      atMs: r.at_ms, replyTo: r.reply_to ?? null, wantsReply: r.wants_reply === 1, replied: r.replied === 1, accountId: r.account_id ?? null,
    })),
  });
}

/** POST /api/admin/report/status. A report whose sender waits for an answer cannot be solved before it is answered. */
export async function setReportStatus(env: Env, body: any): Promise<Response> {
  if (!STATUSES.includes(body?.status)) return json({ error: 'Statut inconnu.' }, 400);
  const report: any = await env.DB.prepare('SELECT wants_reply, replied FROM reports WHERE id = ?').bind(Number(body.id)).first();
  if (!report) return json({ error: 'Signalement introuvable.' }, 404);
  if (body.status === 'done' && report.wants_reply === 1 && report.replied !== 1) {
    return json({ error: 'Cette personne attend une réponse : répondez-lui, cochez « Réponse envoyée », puis passez la carte en Résolu.' }, 409);
  }
  await env.DB.prepare('UPDATE reports SET status = ? WHERE id = ?').bind(body.status, Number(body.id)).run();
  return json({ success: true });
}

/** POST /api/admin/report/replied. Unchecking it sends a solved report back to « in progress ». */
export async function setReportReplied(env: Env, body: any): Promise<Response> {
  const replied = body?.replied === true ? 1 : 0;
  const res = await env.DB.prepare(
    `UPDATE reports SET replied = ?, status = CASE WHEN ? = 0 AND status = 'done' AND wants_reply = 1 THEN 'doing' ELSE status END WHERE id = ?`
  ).bind(replied, replied, Number(body?.id)).run();
  return res.meta.changes ? json({ success: true }) : json({ error: 'Signalement introuvable.' }, 404);
}
