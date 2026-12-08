# 79. The IMDb episode numbering comes through the Worker

Date: 2026-12-08

## Status

Accepted. Amends [ADR 0048](0048-episode-numbering-follows-the-add-ons.md) (where the numbering comes from); applies
[ADR 0026](0026-own-tmdb-catalog-and-extension-vocabulary.md) (no former product names, symbols included).

## Context

Since 2026-11-23 the apps fetched a series' IMDb-numbered episode list straight from a public Stremio metadata
service, so its name and address sat in the binaries (`EpisodeNumbering`, its payload type, the URL).
`scripts/check-user-facing-terms.sh` flagged it, together with four false positives (doc comments quoting examples, an
API path and a JSON key), and had been failing on `main` since, so it protected nothing.

## Decision

- The Worker serves `GET /api/episodes/<imdb id>` (`backend/src/episode-numbering.ts`): it accepts only `tt` followed
  by digits, relays the list unchanged and lets the device cache it a day (`Cache-Control: public, max-age=86400`),
  so reopening a series costs no Worker request.
- The apps ask `\(apiBaseURL)/api/episodes/<id>`; the Swift code no longer names the service (`imdbEpisodes`,
  `EpisodeListPayload`, `align(tmdb:imdb:)`). The compiled binary passes the check.
- The check skips comment lines and allows `"/api/…"` paths and `json["…"]` keys; a probe file with
  `Text("Ajouter un add-on")` is still caught.

## Consequences

- One Worker request per series per device per day at most, within the free plan (ADR 0063).
- If the Worker is unreachable, episodes keep TMDB's numbering, as when the service did not know a series.
- Builds already installed keep calling the service directly until they update.
