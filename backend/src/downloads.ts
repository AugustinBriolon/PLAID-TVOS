/**
 * Offline downloads are offered only for streams from allowed extensions (ADR 0037): App Review forbids saving
 * media from arbitrary third-party sources (guideline 5.2.3). The allowlist holds extension URL prefixes.
 */
import { json } from './shared.ts';
import type { Env } from './shared.ts';

/** `https://host/path` without a trailing slash or `/manifest.json`, or null when it is not an https URL. */
export function normalizePrefix(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  let url: URL;
  try { url = new URL(raw.trim()); } catch { return null; }
  if (url.protocol !== 'https:' || url.username || url.password) return null;
  const path = url.pathname.replace(/\/manifest\.json$/i, '').replace(/\/+$/, '');
  return `https://${url.host.toLowerCase()}${path}`;
}

export async function downloadAllowlist(env: Env): Promise<string[]> {
  const rows = await env.DB.prepare('SELECT prefix FROM download_allowlist ORDER BY prefix').all();
  return (rows.results as any[]).map((r) => r.prefix);
}

/** Admin: list, add or remove a prefix. */
export async function handleDownloadAllowlist(env: Env, route: string, body: any): Promise<Response> {
  if (route === 'GET /api/admin/downloads') return json({ prefixes: await downloadAllowlist(env) });
  const prefix = normalizePrefix(body?.prefix);
  if (!prefix) return json({ error: 'Adresse https d’extension attendue.' }, 400);
  if (route === 'POST /api/admin/downloads/add') {
    await env.DB.prepare('INSERT OR IGNORE INTO download_allowlist (prefix, added_at_ms) VALUES (?, ?)').bind(prefix, Date.now()).run();
  } else {
    await env.DB.prepare('DELETE FROM download_allowlist WHERE prefix = ?').bind(prefix).run();
  }
  console.log(JSON.stringify({ audit: 'admin', action: route.endsWith('add') ? 'download_allow' : 'download_disallow', prefix, atMs: Date.now() }));
  return json({ prefixes: await downloadAllowlist(env) });
}
