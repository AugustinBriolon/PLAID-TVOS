# 69. An explorable calendar turned with the clickpad, a search inside Ma liste, and a search that forgives typos

Date: 2026-12-02

## Status

Accepted. Builds on [ADR 0068](0068-rail-from-focus-failures-and-picture-calendar.md) (picture calendar) and
[ADR 0046](0046-one-search-for-titles-people-and-studios.md) (one search for titles, people and studios).

## Context

The owner, on the build of 2026-12-02:

- On Apple TV only the days with a release took focus: the month could not be explored day by day.
- Months changed with two small buttons; the clickpad's circular gesture, already used to seek in the player, should
  turn them both ways.
- Ma liste had no way to find a title in a long list.
- Search had no typo tolerance: « spiederman » found nothing. Expected, as on Netflix or Prime Video: the right results,
  and which query was understood.
- While scrolling the iPhone calendar, the month and year in the title should change at once, as in Apple's Calendar.

Search goes from the app to TMDB directly (not through the Worker, so its 10 ms CPU budget is not involved), and
TMDB's `search/multi` matches words, not spellings.

## Decision

- **Every day takes focus** (Apple TV). A day without a release is a bare number that lifts to a white tile when focused;
  the agenda says « Aucune sortie ce jour-là » and offers « Sortie suivante ». A month opens on its next release, else its
  first one, else today when the month holds it, else its 1st (`ReleaseCalendar.openingDay`). Focused days lift by 4 %,
  not 10 %: the focus engine moves from the scaled frame, and a bigger lift covered the 8 pt gap so « right » skipped
  the next day.
- **A circle on the clickpad turns the months.** `RemoteRingInput` (moved from the player to `Design/Components`) feeds
  `RingStepper`: one month per quarter turn, clockwise forward, a reversal answers at once. While it turns, the days and
  buttons are disabled and the focus waits on the month's name (so a swipe does not wander the grid); 0.6 s after the
  last step the focus comes back to the month's opening day. The ring takes the clickpad's only touch callback: the
  cards' tilt is restarted when the calendar closes. A hint shows on the first three openings.
- **Ma liste has its own search**: a field right of « Calendrier » (Apple TV), `.searchable` (iPhone). `LibraryFilter`
  keeps the titles holding the text, punctuation and accents aside, else those starting with a close spelling. With no
  match, Apple TV offers « Chercher dans tout le catalogue » (the Search tab with the text, as Siri's path does).
- **A misspelt search is understood.** `relevanceTier` also compares a compact form (letters and digits, a leading
  article dropped): « spiderman » is a name match for « Spider-Man ». When no result's name resembles the query,
  `QueryCorrection` sends up to three shorter probes to TMDB (one word: its start; several: each word), picks the name
  closest to what was typed (edit distance with swaps, at least 0.75 similar, the shorter name on a tie), and the search
  runs again with it. The page says « Résultats pour « Spider-Man » » with « Rechercher « spiederman » » to search the text
  as typed.
- **No animation on the month's name** on either platform: it changes at once.

## Measured on the simulators, 2026-12-02 (live TMDB)

| Query | Before | After |
|---|---|---|
| « spiederman » | Aucun résultat | « Résultats pour « Spider-Man » », the Spider-Man films |
| « christofer nolan » | Aucun résultat | « Résultats pour « Christopher Nolan » », « Réalisé par Christopher Nolan » first |
| « harry poter » | Aucun résultat | « Résultats pour « Harry Potter » », the eight films |

| Apple TV route | Result |
|---|---|
| 15: « right » across the first week of December | every day reached, Friday 4 and Saturday 5 without a release included |
| 15: Ma liste title row | « Rechercher dans Ma liste » right of « Calendrier », reached from the cards above |

## Consequences

- A misspelt query costs up to four more TMDB requests, only when the first answer is weak.
- A typo in the first three letters of a one-word query (« psiderman ») is not caught: every probe keeps them.
  More broadly TMDB cannot be probed out of a typo in the middle of a word (« hunnger »): [ADR 0070](0070-a-carried-index-of-names-for-typo-correction.md)
  adds an index of known names carried by the apps, tried first.
- The title-row controls (« Calendrier », the Ma liste search, the calendar's arrows) share one size and border
  (`HeaderControl`): 64 pt high, a capsule, a hairline border at rest, white when focused.
- The circular gesture cannot be driven by XCUIRemote or the simulator: `RingStepper` is unit-tested, the feel is checked
  on an Apple TV.
- On iPhone, no match in Ma liste shows the system's « Aucun résultat »: the tab bar has no selection to drive the Search
  tab from there.
