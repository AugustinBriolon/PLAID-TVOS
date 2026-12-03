# 72. Search results as rows, films and series first, each with « Voir tout »

Date: 2026-12-02

## Status

Accepted. Supersedes the « Tout · Films · Séries · Personnes » filter of
[ADR 0046](0046-one-search-for-titles-people-and-studios.md); its ranking and spotlight stay.

## Context

- The owner wants the search page to show films and series first, then one row per other kind of result, each with
  « Voir tout » opening a page of its own, as Stremio does.
- Stremio's Apple TV binary (read for ADR 0068) names the pieces: `SearchVC+tvOS`, `CatalogHeader`, `SeeMoreCatalogItem`
  (a « see more » tile at the end of a row, in its tvOS folder) and `CatalogGridVC` (the page behind it).
- Plaid already had a paged poster grid, `HubCatalogView` / `MobileHubCatalogView` with `HubCatalogViewModel`, used by
  studios, networks and platforms.

## Decision

- **Rows, in a fixed order** (`SearchViewModel.sections`): Films, Séries, then the works of the person or studio the
  query names (« Réalisé par Christopher Nolan »), Personnes, Studios. Empty rows are not shown. The filter pills are gone:
  the rows are the filter.
- **« Voir tout » shows more than the row**, page by page:
  - Films and Séries: the hub grid, fed by a new `BrandHub.QuerySource.search(query)` (`search/movie`, `search/tv`,
    paged). No second grid page was written.
  - The named person: their page (the filmography); a named studio: its catalog.
  - Personnes: `PeopleSearchView` / `MobilePeopleSearchView`, `search/person` paged (`PeopleSearchViewModel`).
  - Studios: every studio TMDB found (the row shows ten).
  - It searches the query the results answer: the correction when the typed text was misspelt (ADR 0069, 0070).
- **Apple TV**: « Voir tout » is a tile at the end of the row (`SeeAllTile`, as Stremio's `SeeMoreCatalogItem`), so it
  lies on the row's own focus path. **iPhone**: a « Voir tout » link at the end of the row's title (`MobileShelfFrame`'s
  accessory), the platform's convention.
- The way back to the typed text (« Rechercher « … » tel quel ») moves after the rows: above them it took the first
  « down » from the keyboard.

## Verified on the Apple TV simulator, live TMDB, 2026-12-02

| Route | Result |
|---|---|
| 13: « dune » | « Films » above « Séries »; the Films row ends on « Voir tout »; the grid « Films · Résultats pour « dune » » opens and pages; Menu comes back to « Voir tout » |
| 18: « Hunnger Game » | « down » from the keyboard lands on a title, not on the correction; « Rechercher « Hunnger Game » tel quel » waits after the rows |
| Unit tests | row order with every kind; « Voir tout » uses the corrected query; films grid and people page page through TMDB, a title on two pages shown once |

## Consequences

- A « Voir tout » grid follows TMDB's order for `search/movie`, not the row's ranking (popularity × closeness of name):
  the first titles of the grid can differ from the row's.
- The rows show what `search/multi` returned (its first page): « Voir tout » is where the rest is.

## Amendment (2026-12-03): « Voir tout » on the title line, on Apple TV too

The row ended on a tile the size of a card, with an arrow in a circle: the owner found it heavy and asked for the
iPhone's place, the end of the row's title line. `SeeAllLink` replaces `SeeAllTile`: the words and a chevron at rest,
nothing around them; the white capsule of every focused control under the remote.

A link above the cards would catch the focus on the way down a page (« down » from the keyboard would land on it, not
on the first film). So it takes the focus only while its row has it (`shelfRowIsActive`): « up » from any card
reaches it, « down » a page goes from cards to cards. It also keeps the focus when it was the last thing focused in
its row, so coming back from the page it opened lands on it again. Checked by route 13 of the focus audit.

Given up: reaching « Voir tout » by going right past the last card. Known wart: after leaving the link upwards, it
can take the focus on the way back down until a card of its row is focused.
