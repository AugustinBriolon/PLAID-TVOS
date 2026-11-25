/**
 * TMDB for the Samsung TV app (ADR 0059): it asks the Worker, which adds the API key, so the key never ships in a
 * web page. Read-only, and only the endpoints the app uses.
 */
import { json } from './shared.ts';
import type { Env } from './shared.ts';

const TMDB = 'https://api.themoviedb.org/3/';
const ALLOWED = /^(trending\/(movie|tv|all)\/(day|week)|discover\/(movie|tv)|search\/multi|(movie|tv)\/\d{1,9}(\/(external_ids|season\/\d{1,3}|recommendations))?)$/;
const TIMEOUT_MS = 8000;

/** GET /api/tmdb/<path>?… */
export async function proxyTmdb(env: Env, url: URL): Promise<Response> {
  if (!env.TMDB_API_KEY) return json({ error: 'Catalogue indisponible.' }, 503);
  const path = url.pathname.slice('/api/tmdb/'.length);
  if (!ALLOWED.test(path)) return json({ error: 'Chemin non autorisé.' }, 404);
  const target = new URL(TMDB + path);
  for (const [key, value] of url.searchParams) if (key !== 'api_key') target.searchParams.set(key, value);
  target.searchParams.set('api_key', env.TMDB_API_KEY);
  try {
    const answer = await fetch(target, { signal: AbortSignal.timeout(TIMEOUT_MS) });
    return new Response(answer.body, {
      status: answer.status,
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
        // Catalogs change slowly: the TV and Cloudflare may reuse an answer for an hour.
        'Cache-Control': answer.ok ? 'public, max-age=3600' : 'no-store',
      },
    });
  } catch {
    return json({ error: 'Catalogue injoignable.' }, 502);
  }
}
