# 88. Saga, guide and comparison pages, with a frozen TMDB snapshot

Date: 2026-12-09

## Status

Accepted. Phase 2 of [docs/seo-geo-brief-2026-12-09.md](../seo-geo-brief-2026-12-09.md). Builds on
[ADR 0087](0087-static-marketing-pages-on-pages.md) (static pages) and [ADR 0044](0044-saga-universes-and-viewing-orders.md) (curated
viewing orders).

## Context

- Saga watch-order queries ("ordre des films Marvel") are the largest search volume Plaid TV can honestly own: the
  apps already carry 11 curated, sourced orders (`scripts/saga-timelines/universes.json`).
- Those orders hold TMDB ids only; names, dates and lengths come from TMDB at run time. The commercial agreement with
  TMDB is not signed yet (brief D7; draft in `docs/release/tmdb-commercial-request.md`). The owner chose on 2026-12-09
  to publish the saga pages now, as text only, with TMDB credited.
- Comparison pages are cited by answer engines only when each cell is true and sourced; a wrong cell is worse than none.

## Decision

- **TMDB snapshot.** `node backend/scripts/fetch-saga-titles.ts` asks TMDB through the Worker's existing relay
  (`/api/tmdb/movie|tv/...`, no key on the machine) for the French title, date and length of every entry, and writes
  `backend/src/pages/saga-titles.json`, committed. The site build reads only that file: it stays reproducible offline
  and sends nothing to TMDB per visit. No posters, no images; each saga page says « Titres, dates et durées : TMDB ».
  Run it again when `universes.json` changes.
- **Pages** (all static, `backend/src/pages/`):
  - `site-sagas.ts`: `/sagas/` and one page per universe, with the story order (source shown), the release order,
    counts, total film length, the universe's advice, FAQ and two `ItemList` JSON-LD nodes.
  - `site-guides.ts`: `/guides/` (hub), `/guides/profil-enfant-apple-tv/`, `/guides/sous-titres-francais-apple-tv/`,
    `/guides/lire-mkv-apple-tv/` and `/extensions/creer/` (what the apps send to and read from an extension, taken from
    `AddonManifest`, `StreamItem`, `AddonSubtitle` and `MediaService`, without naming the protocol's origin).
  - `site-compare.ts`: `/meilleures-apps-apple-tv/` (Plaid TV labelled « notre app ») and `/comparatif/infuse/`,
    `/plex/`, `/justwatch/`, `/app-tv-apple/`. Facts checked on 2026-12-09, each with its source link; a row with no
    sure source on both sides is left out, a cell we cannot prove shows « — ». Each page says when the other app is the
    better choice.
- **Breadcrumbs** skip a folder that has no page (`/comparatif/`), so no page links to a 404; the test enforces it.
- The product page links to `/sagas/`; the footer and the top bar of static pages link to Sagas and Guides.

## Consequences

- If TMDB refuses or asks to remove derived data, delete `saga-titles.json` and the saga pages (or replace the titles
  with hand-written ones); nothing else depends on them.
- Comparison facts age: the pages show their check date. Re-check them, at least every quarter or when a compared app
  changes plan or price, and update `CHECKED` in `site-compare.ts`.
- 32 URLs in the sitemap; `_routes.json` uses 27 of Pages' 100 rules.
