/**
 * Account data shared by the account API (index.ts) and the admin API (admin.ts): extensions, household and per
 * profile (ADR 0062), and profile deletion. One implementation, so the admin applies the portal's rules.
 */

import { MAX_EXTENSIONS_PER_ACCOUNT, normalizeProfileId } from './shared.ts';
import type { Env } from './shared.ts';

/** Same contract as tvOS ExtensionStore.cleanURL — strip /manifest.json so D1 UNIQUE cannot be bypassed. */
export function normalizeAddonUrl(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  let base = raw.trim();
  while (base.endsWith('/')) base = base.slice(0, -1);
  if (base.toLowerCase().endsWith('/manifest.json')) {
    base = base.slice(0, -'/manifest.json'.length);
  }
  while (base.endsWith('/')) base = base.slice(0, -1);
  if (!/^https?:\/\//i.test(base)) return null;
  try {
    const u = new URL(base);
    if (!u.host) return null;
  } catch {
    return null;
  }
  return base;
}

/** Each profile's own extensions (ADR 0062), keyed by lowercase profile id; profiles without any are absent. */
export async function profileAddons(env: Env, accountId: string): Promise<Record<string, string[]>> {
  const rows = await env.DB.prepare(
    'SELECT profile_id, manifest_url FROM profile_addons WHERE account_id = ? ORDER BY installed_at ASC'
  ).bind(accountId).all();
  const byProfile: Record<string, string[]> = {};
  for (const row of rows.results as any[]) {
    (byProfile[String(row.profile_id)] ??= []).push(String(row.manifest_url));
  }
  return byProfile;
}

/** The profile an extension request names, when it names one: it must be one of the account's profiles. */
export async function addonProfile(env: Env, accountId: string, raw: unknown): Promise<string | null | 'invalid'> {
  if (raw === undefined || raw === null || raw === '') return null;
  const pid = normalizeProfileId(raw);
  if (!pid) return 'invalid';
  const row = await env.DB.prepare('SELECT 1 FROM profiles WHERE account_id = ? AND lower(id) = ?').bind(accountId, pid).first();
  return row ? pid : 'invalid';
}

/** Collapse /manifest.json twins and rewrite rows to the canonical base URL. */
export async function canonicalizeAddons(env: Env, accountId: string): Promise<string[]> {
  const rows = await env.DB.prepare(
    'SELECT manifest_url FROM addons WHERE account_id = ? ORDER BY installed_at ASC'
  ).bind(accountId).all();
  const canonical: string[] = [];
  const seen = new Set<string>();
  for (const row of rows.results as any[]) {
    const raw = String(row.manifest_url || '');
    const norm = normalizeAddonUrl(raw);
    if (!norm) {
      await env.DB.prepare(
        'DELETE FROM addons WHERE account_id = ? AND manifest_url = ?'
      ).bind(accountId, raw).run();
      continue;
    }
    if (seen.has(norm)) {
      await env.DB.prepare(
        'DELETE FROM addons WHERE account_id = ? AND manifest_url = ?'
      ).bind(accountId, raw).run();
      continue;
    }
    seen.add(norm);
    if (raw !== norm) {
      await env.DB.prepare(
        'DELETE FROM addons WHERE account_id = ? AND manifest_url = ?'
      ).bind(accountId, raw).run();
      await env.DB.prepare(
        `INSERT INTO addons (account_id, manifest_url, installed_at)
         VALUES (?, ?, CURRENT_TIMESTAMP)
         ON CONFLICT(account_id, manifest_url) DO NOTHING`
      ).bind(accountId, norm).run();
    }
    canonical.push(norm);
  }
  return canonical;
}

export type AddonChange =
  | { ok: true; manifestUrl: string; profileId: string | null }
  | { ok: false; status: number; error: string; code?: string };

/** Adds an extension to the household, or to one profile when `profileId` names one of the account's profiles. */
export async function addAddon(env: Env, accountId: string, manifestUrl: unknown, profileId: unknown): Promise<AddonChange> {
  const clean = normalizeAddonUrl(manifestUrl);
  if (!clean) return { ok: false, status: 400, error: 'URL d\'extension invalide (doit commencer par https://).' };
  const profile = await addonProfile(env, accountId, profileId);
  if (profile === 'invalid') return { ok: false, status: 400, error: 'Profil inconnu.' };
  const current = profile ? ((await profileAddons(env, accountId))[profile] ?? []) : await canonicalizeAddons(env, accountId);
  if (!current.includes(clean)) {
    if (current.length >= MAX_EXTENSIONS_PER_ACCOUNT) {
      const where = profile ? 'ce profil' : 'ce compte';
      return { ok: false, status: 403, error: `Impossible d’ajouter une extension de plus sur ${where}.`, code: 'too_many' };
    }
    await (profile
      ? env.DB.prepare('INSERT INTO profile_addons (account_id, profile_id, manifest_url) VALUES (?, ?, ?) ON CONFLICT DO NOTHING')
          .bind(accountId, profile, clean)
      : env.DB.prepare('INSERT INTO addons (account_id, manifest_url, installed_at) VALUES (?, ?, CURRENT_TIMESTAMP) ON CONFLICT DO NOTHING')
          .bind(accountId, clean)
    ).run();
  }
  return { ok: true, manifestUrl: clean, profileId: profile };
}

/** Removes an extension from the household (every spelling of it) or from one profile. */
export async function removeAddon(env: Env, accountId: string, manifestUrl: unknown, profileId: unknown): Promise<AddonChange> {
  const clean = normalizeAddonUrl(manifestUrl) || (typeof manifestUrl === 'string' ? manifestUrl.trim() : '');
  if (!clean) return { ok: false, status: 400, error: 'URL d\'extension requise.' };
  const profile = await addonProfile(env, accountId, profileId);
  if (profile === 'invalid') return { ok: false, status: 400, error: 'Profil inconnu.' };
  if (profile) {
    await env.DB.prepare('DELETE FROM profile_addons WHERE account_id = ? AND profile_id = ? AND manifest_url = ?')
      .bind(accountId, profile, clean).run();
    return { ok: true, manifestUrl: clean, profileId: profile };
  }
  // Drop every spelling of the same addon (with/without /manifest.json).
  const rows = await env.DB.prepare('SELECT manifest_url FROM addons WHERE account_id = ?').bind(accountId).all();
  for (const row of rows.results as any[]) {
    const raw = String(row.manifest_url || '');
    if (raw === clean || normalizeAddonUrl(raw) === clean) {
      await env.DB.prepare('DELETE FROM addons WHERE account_id = ? AND manifest_url = ?').bind(accountId, raw).run();
    }
  }
  return { ok: true, manifestUrl: clean, profileId: null };
}

export async function deleteProfileEverywhere(env: Env, accountId: string, profileId: string, deletedAtMs: number) {
  const pid = normalizeProfileId(profileId) || profileId.toLowerCase();
  await env.DB.batch([
    env.DB.prepare('DELETE FROM profiles WHERE account_id = ? AND lower(id) = ?').bind(accountId, pid),
    env.DB.prepare('DELETE FROM my_list WHERE account_id = ? AND lower(profile_id) = ?').bind(accountId, pid),
    env.DB.prepare('DELETE FROM title_feedback WHERE account_id = ? AND profile_id = ?').bind(accountId, pid),
    env.DB.prepare('DELETE FROM playback_progress WHERE account_id = ? AND lower(profile_id) = ?').bind(accountId, pid),
    env.DB.prepare('DELETE FROM profile_addons WHERE account_id = ? AND profile_id = ?').bind(accountId, pid),
    env.DB.prepare(`
      INSERT INTO sync_tombstones (account_id, profile_id, entity_type, entity_id, deleted_at_ms)
      VALUES (?, ?, 'profile', ?, ?)
      ON CONFLICT(account_id, profile_id, entity_type, entity_id) DO UPDATE SET
        deleted_at_ms = MAX(deleted_at_ms, excluded.deleted_at_ms)
    `).bind(accountId, pid, pid, deletedAtMs),
  ]);
}
