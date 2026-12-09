# 89. Every curated saga of the apps on the site, and no English site yet

Date: 2026-12-09

## Status

Accepted. Phase 3 of [docs/seo-geo-brief-2026-12-09.md](../seo-geo-brief-2026-12-09.md). Extends
[ADR 0088](0088-saga-guide-and-comparison-pages.md); changes the phase 3 scope of the brief (§9).

## Context

- The brief planned 50 to 100 saga pages. The apps curate 23 sagas (`curatedCollectionIDs` in
  `Sources/Models/DiscoveryModels.swift`); 11 of them are universes with their own story order (ADR 0044), the
  other 12 keep their release order because the story follows it, except Terminator and X-Men, whose rival
  timelines have no agreed order. A site page for a saga the apps do not curate would promise something the apps
  do not show (App Review 2.3.1, brief R5).
- The apps' interface is French only: an English site would send visitors to an app they cannot read (brief D3).
- A static `/calendrier/` page of release dates would go stale within days, and news sites own those queries.
- The site build had no way to read a TMDB collection: the Worker's relay allowed movies, series and seasons only.

## Decision

- **Sagas follow the apps.** `scripts/fetch-saga-titles.ts` reads `curatedCollectionIDs` from Swift, skips the
  collections that open a universe, and snapshots each other collection's released films into `saga-titles.json`
  (`collections`, in the apps' order). `site-sagas.ts` renders one release-order page per collection; a name and a
  slug per collection are required, and the build fails on a curated saga without them. Terminator and X-Men carry a
  note saying why no story order is given. The hub lists all 23.
- **Relay.** `/api/tmdb/collection/<id>` is allowed, read-only like the others (additive; the TV web apps' paths are
  unchanged and pinned by the test).
- **Guides instead of a calendar page:** `/guides/calendrier-sorties-series/` (how Plaid TV's calendar and reminders
  work), `/guides/importer-letterboxd/`, `/guides/top-shelf-apple-tv/`.
- **No `/en/`** until the apps are localized.

## Consequences

- A saga added to `curatedCollectionIDs` needs an entry in `COLLECTIONS` (`site-sagas.ts`), then
  `node scripts/fetch-saga-titles.ts` and `node scripts/build-site.ts`.
- New films appear on the site only when the snapshot is taken again; the pages say « relevés le 9 décembre 2026 ».
- 47 URLs in the sitemap.
