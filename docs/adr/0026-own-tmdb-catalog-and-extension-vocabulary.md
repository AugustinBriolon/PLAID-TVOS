# 26. Own TMDB catalog and "extension" vocabulary

Date: 2026-11-13

## Status

Accepted

## Context

App Review rejected version 2.0 under guideline 4.3(a) (similar binary, metadata or concept to other apps).
The audit showed why Plaid looked like one more third-party media-center client:

- home rows, search and title pages came from a third-party catalog service; only enrichment used TMDB;
- the UI, the web portal and the legal page used that ecosystem's vocabulary ("addons", "instant", "torrent");
- the store listing was the generic "bring your own sources player" pitch.

## Decision

- **Catalog:** home rows (`discover`), search and title pages (including every season and episode) come from
  TMDB through `TMDBService` (`fetchPopular`, `search`, `fetchTitle`). Episode ids stay `tt…:season:episode`
  (IMDb id from TMDB `external_ids`) so stream extensions keep working; `tmdb:` ids are a fallback.
  Library entries saved with IMDb ids still open: `fetchTitle` resolves them with TMDB `find`.
- **Vocabulary:** user-visible copy says "extension" (app, local config page, web portal, legal page).
  Internal names (`ExtensionStore`, `MediaService`, storage keys, API routes) are unchanged: not user-visible,
  renaming them would only add migration risk.
- **Guard:** `scripts/check-user-facing-terms.sh [Plaid.app]` fails on banned terms in Swift string literals and
  in the compiled binary's sentence strings. Run it before every archive.
- Behaviour is unchanged: the same extensions return the same streams; `custom-scheme` links are still accepted.

## Consequences

- One metadata source (TMDB) instead of two: fewer requests per title page, localized titles everywhere.
- Ratings shown are TMDB averages (no longer IMDb ratings); the UI never labelled them as IMDb.
- Season 0 (specials) is listed like before; `firstEpisode` already skips it.
- The legacy artwork fallback for IMDb ids (`ArtworkProviding`) is kept for library entries saved before this change.
- Unit tests cannot read the source tree on the Apple TV, so the term guard is a script, not a Swift test.
