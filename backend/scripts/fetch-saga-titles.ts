/**
 * Snapshots the French title, date and length of every entry of scripts/saga-timelines/universes.json into
 * src/pages/saga-titles.json, for the static /sagas/ pages (ADR 0088). Asks TMDB through the Worker's relay, so no
 * key is needed here; text only, no images. Run when universes.json changes, then `node scripts/build-site.ts`:
 *   cd backend && node scripts/fetch-saga-titles.ts
 */

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const RELAY = 'https://plaid-tv.pages.dev/api/tmdb';
const here = dirname(fileURLToPath(import.meta.url));
const universes = JSON.parse(readFileSync(join(here, '../../scripts/saga-timelines/universes.json'), 'utf8')).universes;

export interface SagaTitle { title: string; date: string; minutes?: number; episodes?: number }

async function get(path: string): Promise<any> {
  const answer = await fetch(`${RELAY}/${path}?language=fr-FR`);
  if (!answer.ok) throw new Error(`${path}: HTTP ${answer.status}`);
  return answer.json();
}

const titles: Record<string, SagaTitle> = {};
for (const universe of universes) {
  for (const entry of universe.entries) {
    if (entry.movie) {
      const movie = await get(`movie/${entry.movie}`);
      titles[`movie:${entry.movie}`] = { title: movie.title, date: movie.release_date, minutes: movie.runtime || undefined };
    } else if (entry.tv && entry.season) {
      const [show, season] = await Promise.all([get(`tv/${entry.tv}`), get(`tv/${entry.tv}/season/${entry.season}`)]);
      titles[`tv:${entry.tv}:${entry.season}`] = { title: `${show.name}, saison ${entry.season}`, date: season.air_date, episodes: season.episodes?.length };
    } else if (entry.tv) {
      const show = await get(`tv/${entry.tv}`);
      titles[`tv:${entry.tv}`] = { title: show.name, date: show.first_air_date, episodes: show.number_of_episodes };
    }
  }
}

const target = join(here, '../src/pages/saga-titles.json');
writeFileSync(target, `${JSON.stringify(titles, null, 1)}\n`);
console.log(`wrote ${Object.keys(titles).length} titles to src/pages/saga-titles.json`);
