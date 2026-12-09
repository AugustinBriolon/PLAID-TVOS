/**
 * Snapshots the French title, date and length of every entry of scripts/saga-timelines/universes.json, and the
 * released films of every other curated saga of the apps (`curatedCollectionIDs` in Sources/Models/DiscoveryModels.swift),
 * into src/pages/saga-titles.json, for the static /sagas/ pages (ADR 0088, 0089). Asks TMDB through the Worker's
 * relay, so no key is needed here; text only, no images. Run when universes.json changes, then `node scripts/build-site.ts`:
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

// The apps' curated sagas, read from Swift so the site never lists a saga the apps do not (ADR 0089).
const swift = readFileSync(join(here, '../../Sources/Models/DiscoveryModels.swift'), 'utf8');
const curated = [...swift.match(/curatedCollectionIDs: \[Int\] = \[([^\]]*)\]/)![1].matchAll(/^\s*(\d+),/gm)].map((m) => Number(m[1]));
const inUniverses = new Set(universes.flatMap((u: { collections: number[] }) => u.collections));
const today = new Date().toISOString().slice(0, 10);
const collections: Record<string, { name: string; order: number; films: string[] }> = {};
for (const [order, id] of curated.entries()) {
  if (inUniverses.has(id)) continue;
  const collection = await get(`collection/${id}`);
  const films: string[] = [];
  for (const part of collection.parts) {
    if (!part.release_date || part.release_date > today) continue; // the apps leave unreleased films out too
    const movie = await get(`movie/${part.id}`);
    titles[`movie:${part.id}`] = { title: movie.title, date: movie.release_date, minutes: movie.runtime || undefined };
    films.push(`movie:${part.id}`);
  }
  collections[String(id)] = { name: collection.name, order, films };
}

const target = join(here, '../src/pages/saga-titles.json');
writeFileSync(target, `${JSON.stringify({ titles, collections }, null, 1)}\n`);
console.log(`wrote ${Object.keys(titles).length} titles and ${Object.keys(collections).length} collections to src/pages/saga-titles.json`);
