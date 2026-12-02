# 70. The apps carry an index of known names to correct a misspelt search

Date: 2026-12-02

## Status

Accepted. Completes [ADR 0069](0069-explorable-calendar-ring-months-and-forgiving-search.md), whose correction by
shorter TMDB queries stays as the fallback.

## Context

- The owner typed « Hunnger Game » on the build carrying ADR 0069's correction and got nothing.
- Measured on TMDB's `search/multi` (fr-FR, 2026-12-02): « hunnger game » 0 result, « hunnger » 0, « hunng » 0, « hunn »
  people named Hunn, « hun » Attila, « game » Game of Thrones. TMDB matches words, not spellings: no shorter query leads
  from « hunnger » to « Hunger ». Probing TMDB cannot correct a typo in the middle of a word.
- The plan behind ADR 0069 had ruled a carried dictionary out (maintenance). The measurement overrules it.

## Decision

- **`Sources/Resources/SearchIndex.tsv`**, in both apps: the names of the best-known films and series, in French and
  under their original title, and of the people who made them. Built by `scripts/search-index/build.py` from TMDB:
  popular and top-rated films and series, popular people, and the eight leading actors and the director of the 2,000
  most-rated films and 800 most-rated series (« popular people » follows the news and missed Leonardo DiCaprio).
  35,925 names, 767 KB. Names the remote's keyboard cannot type (non-Latin) are left out.
- **`SearchIndex`** (`Sources/Services`, Foundation only, shared by Apple TV and iPhone): every name gives its
  spellings — each word, and its first one, two and three words run together, punctuation and a leading article aside.
  A query is compared to them by edit distance with swaps: one edit allowed under 7 letters, two from 7, three from 12;
  the closest wins, then the best known, then the shortest way to write it. The whole query first (« hunnger game » →
  « Hunger Games »), then word by word.
- **Used only when TMDB's first answer is weak** (nothing, or no name resembling the query), before the probes of
  ADR 0069: no request, read once on the first misspelt search, off the main thread.

## Measured on the Apple TV simulator, live TMDB, 2026-12-02

| Typed | Before | After |
|---|---|---|
| « Hunnger Game » | Aucun résultat | « Résultats pour « Hunger Games » », the films |
| « le seigneur des anaux » | Aucun résultat | « Le Seigneur des anneaux » |
| « intersetllar » | Aucun résultat | « Interstellar » |
| « breking bad » | Aucun résultat | « Breaking Bad » |
| « leonardo dicapro » | Aucun résultat | « Leonardo DiCaprio », « Avec Leonardo DiCaprio » first |

## Consequences

- The index is as fresh as the last run of the script: run it before a release. A title newer than the index falls back
  to ADR 0069's probes, with their limit (a typo in the first letters).
- 767 KB more in each app.
- A rare word that is one letter from a famous name is corrected to it when TMDB knows nothing under the typed
  spelling; « Rechercher « … » » searches the text as typed.
- The Samsung TV app (web, through the Worker) does not use it: its search is unchanged.
