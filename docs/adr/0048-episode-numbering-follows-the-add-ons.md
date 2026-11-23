# 48. Episode numbering follows the add-ons

Date: 2026-11-23

## Status

Accepted.

## Context

- Hell's Paradise showed one season in Plaid, while Stremio with the same add-ons showed two. TMDB lists its 25
  episodes as one season; IMDb, and Stremio's catalog Cinemeta which follows it, split them 13 + 12.
- Plaid built episode ids from TMDB's numbering (`tt13911284:1:14`). Stream add-ons answer for IMDb's numbering
  (`tt13911284:2:1`): the second season existed nowhere and its episodes found no stream.
- TMDB and IMDb split many series differently, anime above all (cours merged or split, absolute numbering).

## Decision

- For a series with an IMDb id, the title page also reads Cinemeta's episode list
  (`v3-cinemeta.strem.io/meta/series/<imdb>.json`, public, no key) (`EpisodeNumbering`).
- When both number the regular episodes the same way, TMDB's episodes are kept as they are: nothing changes for most
  series.
- When they differ, episodes take Cinemeta's seasons, numbers and ids, and keep TMDB's localized title, summary and
  still, matched by air date (one day apart counts as the same broadcast; regular episodes match regular ones,
  specials specials). An episode TMDB does not have keeps Cinemeta's English text.
- If Cinemeta does not answer, TMDB's numbering is used, as before.

## Options considered

### Option A: Cinemeta's numbering with TMDB's text (chosen)

- Pros: the numbering add-ons use, French text kept, no change where the two agree.
- Cons: one more request per series page.

### Option B: TMDB's "episode groups" (alternative orderings)

- Pros: stays on TMDB.
- Cons: not every series has one, nothing says which group matches IMDb, and add-ons still key on IMDb.

### Option C: ask each add-on for its own meta

- Pros: exactly the add-on's view.
- Cons: few stream add-ons serve metadata; Cinemeta is what they align with.

## Consequences

### Positive

- Seasons split like Stremio's, and their episodes find streams.

### Negative

- One request per series in « Reprendre la lecture » at launch, to move its progress.

### Progress

- A renamed episode carries its former id (`VideoItem.formerID`). At launch, each series in progress is loaded and
  its progress moves from the former id to the new one (`LibraryStore.adoptRenamedEpisodes`), keeping position and
  date; opening a series page does the same. When both ids hold progress (another screen played the new one), the
  more recent wins. The former id gets a deletion record, so the other screens drop it on sync.

### Neutral

- Movies and series without an IMDb id are unchanged.

## References

- [ADR 0026](0026-own-tmdb-catalog-and-extension-vocabulary.md)
