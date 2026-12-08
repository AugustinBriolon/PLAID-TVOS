/**
 * Episode lists numbered as IMDb does, for series TMDB splits differently (ADR 0048). The apps ask the Worker so the
 * service's name and address never ship in their binaries (ADR 0026, ADR 0079). Read-only, one path shape.
 */
import { json } from './shared.ts';

const SOURCE = 'https://v3-cinemeta.strem.io/meta/series/';
const TIMEOUT_MS = 8000;

/** GET /api/episodes/<imdb id> */
export async function relayEpisodes(url: URL): Promise<Response> {
  const imdbID = url.pathname.slice('/api/episodes/'.length);
  if (!/^tt\d{1,10}$/.test(imdbID)) return json({ error: 'Identifiant invalide.' }, 404);
  try {
    const answer = await fetch(`${SOURCE}${imdbID}.json`, { signal: AbortSignal.timeout(TIMEOUT_MS) });
    return new Response(answer.body, {
      status: answer.status,
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        // Numbering rarely changes: the device's URL cache answers repeat opens for a day, without a Worker request.
        'Cache-Control': answer.ok ? 'public, max-age=86400' : 'no-store',
      },
    });
  } catch {
    return json({ error: 'Épisodes injoignables.' }, 502);
  }
}
