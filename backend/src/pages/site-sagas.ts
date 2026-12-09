/**
 * The /sagas/ pages (ADR 0088): one page per universe of scripts/saga-timelines/universes.json (the viewing orders the
 * apps use, curated and sourced, ADR 0044), with titles, dates and lengths from the TMDB snapshot in saga-titles.json
 * (scripts/fetch-saga-titles.ts). Node only: read at build and test time, never by the Worker.
 */

import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { SitePage } from './site-pages.ts';
import { PUBLIC_ORIGIN } from '../shared.ts';
import { cta } from './site-layout.ts';

interface Entry { movie?: number; tv?: number; season?: number; form?: 'short' | 'special'; importance?: string; game?: string; name?: string; date?: string }
interface Universe { key: string; storyLabel: string; source: string; advice?: string; overview?: string; entries: Entry[] }
interface SagaTitle { title: string; date: string; minutes?: number; episodes?: number }

const here = dirname(fileURLToPath(import.meta.url));
const universes: Universe[] = JSON.parse(readFileSync(join(here, '../../../scripts/saga-timelines/universes.json'), 'utf8')).universes;
const titles: Record<string, SagaTitle> = JSON.parse(readFileSync(join(here, 'saga-titles.json'), 'utf8'));

/** Names and slugs of the universes: what people type, not TMDB's collection names. */
const NAMES: Record<string, { name: string; slug: string; longName?: string }> = {
  starWars: { name: 'Star Wars', slug: 'star-wars' },
  marvel: { name: 'Marvel', slug: 'marvel', longName: 'l’univers Marvel (MCU)' },
  middleEarth: { name: 'Le Seigneur des anneaux', slug: 'seigneur-des-anneaux', longName: 'la Terre du Milieu (Seigneur des anneaux, Hobbit)' },
  matrix: { name: 'Matrix', slug: 'matrix' },
  wizardingWorld: { name: 'Harry Potter', slug: 'harry-potter', longName: 'Harry Potter et Les Animaux fantastiques' },
  fastAndFurious: { name: 'Fast & Furious', slug: 'fast-and-furious' },
  indianaJones: { name: 'Indiana Jones', slug: 'indiana-jones' },
  alien: { name: 'Alien', slug: 'alien' },
  hungerGames: { name: 'Hunger Games', slug: 'hunger-games' },
  madMax: { name: 'Mad Max', slug: 'mad-max' },
  johnWick: { name: 'John Wick', slug: 'john-wick' },
};

const UPDATED = '2026-12-09';
const escapeHtml = (text: string) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

interface Item { key: string; title: string; date: string; kind: 'film' | 'court métrage' | 'épisode spécial' | 'série' | 'jeu vidéo'; minutes?: number; episodes?: number; bonus: boolean }

function item(entry: Entry): Item {
  const bonus = entry.importance === 'bonus' || entry.importance === 'storyBonus';
  if (entry.game) return { key: `game:${entry.game}`, title: entry.name!, date: entry.date!, kind: 'jeu vidéo', bonus };
  const key = entry.movie ? `movie:${entry.movie}` : entry.season ? `tv:${entry.tv}:${entry.season}` : `tv:${entry.tv}`;
  const known = titles[key];
  if (!known) throw new Error(`saga-titles.json has no ${key}: run scripts/fetch-saga-titles.ts`);
  const kind = entry.movie ? (entry.form === 'short' ? 'court métrage' : entry.form === 'special' ? 'épisode spécial' : 'film') : 'série';
  return { key, title: known.title, date: known.date, kind, minutes: known.minutes, episodes: known.episodes, bonus };
}

const year = (date: string) => date.slice(0, 4);
const hours = (minutes: number) => `${Math.floor(minutes / 60)} h ${String(minutes % 60).padStart(2, '0')}`;
const detail = (i: Item) =>
  [i.kind === 'film' ? '' : i.kind, i.minutes ? hours(i.minutes) : '', i.episodes ? `${i.episodes} épisode${i.episodes > 1 ? 's' : ''}` : '', i.bonus ? 'bonus' : '']
    .filter(Boolean).join(' · ');
const line = (i: Item) => `<li><strong>${escapeHtml(i.title)}</strong> (${year(i.date)})${detail(i) ? ` <span class="kind">${detail(i)}</span>` : ''}</li>`;

function counts(items: Item[]): string {
  const by = (kind: Item['kind']) => items.filter((i) => i.kind === kind).length;
  const parts: [number, string, string][] = [
    [by('film'), 'film', 'films'], [by('série'), 'série ou saison', 'séries ou saisons'],
    [by('court métrage'), 'court métrage', 'courts métrages'], [by('épisode spécial'), 'épisode spécial', 'épisodes spéciaux'],
    [by('jeu vidéo'), 'jeu vidéo', 'jeux vidéo'],
  ];
  const said = parts.filter(([n]) => n > 0).map(([n, one, many]) => `${n} ${n > 1 ? many : one}`);
  return said.length > 1 ? `${said.slice(0, -1).join(', ')} et ${said[said.length - 1]}` : said[0];
}

function sagaPage(universe: Universe): SitePage {
  const { name, slug, longName } = NAMES[universe.key];
  const display = escapeHtml(name);
  const story = universe.entries.map(item);
  const release = story.filter((i) => i.kind !== 'jeu vidéo').sort((a, b) => a.date.localeCompare(b.date));
  const films = story.filter((i) => i.kind === 'film');
  const filmMinutes = films.reduce((sum, i) => sum + (i.minutes ?? 0), 0);
  const storyLabel = universe.storyLabel.replace(/^Ordre/, 'ordre').replace(/'/g, '’');
  const path = `/sagas/${slug}/`;
  const listItems = (items: Item[], label: string) => ({
    '@type': 'ItemList',
    name: `${name} : ${label}`,
    itemListOrder: 'https://schema.org/ItemListOrderAscending',
    numberOfItems: items.length,
    itemListElement: items.map((i, n) => ({ '@type': 'ListItem', position: n + 1, name: `${i.title} (${year(i.date)})` })),
  });
  return {
    path,
    title: `${name.replace(/^Le /, '')} : dans quel ordre regarder ? | Plaid TV`,
    description: [`${name} dans l’ordre de sortie et dans l’${storyLabel} : ${counts(story)}, avec années et durées.`,
      `${name} dans l’ordre de sortie et dans l’${storyLabel}, avec les années et les durées de chaque titre.`].find((d) => d.length <= 155)!,
    h1: `${display} : dans quel ordre regarder ?`,
    lead:
      `${escapeHtml(longName ? longName[0].toUpperCase() + longName.slice(1) : name)} compte ${counts(story)}. Dans l’ordre de sortie, commencez par ` +
      `<strong>${escapeHtml(release[0].title)}</strong> (${year(release[0].date)}) ; dans l’${storyLabel}, par ` +
      `<strong>${escapeHtml(story[0].title)}</strong> (${year(story[0].date)}). Plaid TV, l’app films et séries pour Apple TV, ` +
      'iPhone et iPad, passe d’un ordre à l’autre d’une touche.',
    updated: UPDATED,
    crumb: name,
    body: `
  ${universe.overview ? `<p>${escapeHtml(universe.overview)}</p>` : ''}
  ${universe.advice ? `<blockquote>${escapeHtml(universe.advice)}</blockquote>` : ''}
  <h2>${display} dans l’${storyLabel}</h2>
  <ol class="order">
    ${story.map(line).join('\n    ')}
  </ol>
  <p class="note">Source de cet ordre : ${escapeHtml(universe.source)}.</p>

  <h2>${display} dans l’ordre de sortie</h2>
  <ol class="order">
    ${release.map(line).join('\n    ')}
  </ol>

  <h2>En chiffres</h2>
  <table class="facts">
    <tbody>
      <tr><th scope="row">Au total</th><td>${counts(story)}</td></tr>
      ${films.length ? `<tr><th scope="row">Durée des films</th><td>${hours(filmMinutes)} pour ${films.length} film${films.length > 1 ? 's' : ''}</td></tr>` : ''}
      <tr><th scope="row">Premier sorti</th><td>${escapeHtml(release[0].title)} (${year(release[0].date)})</td></tr>
      <tr><th scope="row">Dernier sorti</th><td>${escapeHtml(release[release.length - 1].title)} (${year(release[release.length - 1].date)})</td></tr>
    </tbody>
  </table>

  <h2>Les deux ordres sur votre Apple TV</h2>
  <p>Dans Plaid TV, la page de chaque saga se lit dans l’ordre de sortie ou dans l’${storyLabel}, d’une touche de la
    télécommande, avec ce que vous avez déjà vu. Chaque fiche indique les plateformes où regarder le titre.</p>
  ${cta(`sagas-${slug}`)}
  <p class="note">Titres, dates et durées : TMDB, relevés le 9 décembre 2026.</p>`,
    faq: [
      [`Dans quel ordre regarder ${name} ?`, `Pour une première fois, l’ordre de sortie, qui commence par ${release[0].title} (${year(release[0].date)}). Pour suivre l’histoire, l’${storyLabel} commence par ${story[0].title} (${year(story[0].date)}).${universe.advice ? ` ${universe.advice}` : ''}`],
      [`Combien y a-t-il de titres dans ${name} ?`, `${counts(story)[0].toUpperCase()}${counts(story).slice(1)}, au 9 décembre 2026.`],
      ...(films.length ? [[`Combien de temps faut-il pour regarder tous les films ${name} ?`, `${hours(filmMinutes)} pour les ${films.length} films, sans les séries ni les courts métrages.`] as [string, string]] : []),
    ],
    extraJsonLd: [listItems(story, universe.storyLabel), listItems(release, 'ordre de sortie')],
  };
}

export const SAGA_PAGES: SitePage[] = universes.map(sagaPage);

export const sagaHub: SitePage = {
  path: '/sagas/',
  title: 'Ordre des sagas de films et séries | Plaid TV',
  description: `Dans quel ordre regarder ${SAGA_PAGES.length} sagas : Star Wars, Marvel, Le Seigneur des anneaux, Harry Potter… Ordre de sortie et ordre de l’histoire.`,
  h1: 'Les sagas dans l’ordre',
  lead:
    `Dans quel ordre regarder Star Wars, Marvel ou Harry Potter ? Voici ${SAGA_PAGES.length} sagas dans l’ordre de sortie et ` +
    'dans l’ordre de l’histoire, avec les années, les durées et la source de chaque ordre. Plaid TV, l’app films et ' +
    'séries pour Apple TV, iPhone et iPad, montre les deux ordres sur votre télé.',
  updated: UPDATED,
  crumb: 'Sagas',
  body: `
  <ul class="saga-list">
    ${universes.map((u, n) => `<li><a href="${SAGA_PAGES[n].path}">${escapeHtml(NAMES[u.key].name)}</a> <span class="kind">${counts(u.entries.map(item))}</span></li>`).join('\n    ')}
  </ul>
  ${cta('sagas')}
  <p class="note">Titres, dates et durées : TMDB, relevés le 9 décembre 2026.</p>`,
  extraJsonLd: [{
    '@type': 'ItemList',
    name: 'Sagas',
    itemListElement: SAGA_PAGES.map((p, n) => ({ '@type': 'ListItem', position: n + 1, url: `${PUBLIC_ORIGIN}${p.path}`, name: p.crumb })),
  }],
};
