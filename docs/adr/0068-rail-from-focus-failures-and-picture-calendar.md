# 68. The rail follows the focus engine's failures, and the calendar shows each release's picture

Date: 2026-12-01

## Status

Accepted. Amends [ADR 0010](0010-custom-icon-rail-navigation.md) (rail entry and exit) and
[ADR 0032](0032-focus-audit-with-a-scripted-remote.md) (adds route 15, runs on the tvOS simulator).

## Context

- The owner reported on Apple TV: in Ma liste, « up » from the « Prochains épisodes » cards never reached the
  calendar button at the far right of the row title; a long swipe down the rail left it for a card of the page;
  « left » from the left-most card sometimes did not open the rail. The calendar itself was a grid of numbers and dots.
- The rail opened from `onMoveCommand` on the pages plus a 0.3 s window after the last focus change. `onMoveCommand`
  fires for clicks on the edge of the touch surface only, never for swipes, and a quick second press fell inside the
  window: both left the rail unreachable.
- Stremio's Apple TV and iPhone apps (UIKit, read from the shipped binaries' type and file names) draw a month grid
  whose days carry the release's artwork (`CalendarDayBackground`, `CalendarArtworkView`, `EpisodeCountView`) beside
  a per-day agenda of episode cells, and steer focus with `UIFocusGuide` and remembered focus.

## Decision

- **Rail entry and exit from the focus engine.** `UIFocusSystem.movementDidFailNotification` with a heading of left
  (nothing left of the focus on the page) opens the rail; with a heading of right while in the rail, focus goes back
  to the page. Swipes and clicks both raise it. Ignored while a full-screen cover (player, calendar, welcome, pricing)
  is shown.
- **Up and down never leave the rail.** When a vertical move takes the focus from the rail to the page, it is given
  back to the icon it left. Only « right » (or a choice) leaves the rail.
- **Row titles are full-width focus sections** (`ShelfRow`, the calendar header): « up » from any card reaches a
  button at the far end of the title line.
- **Calendar (Apple TV):** each day with a release shows the title's backdrop, its name and « +N » when several share
  the day; the page takes the picture of the focused day; the agenda lists that day's releases as cards that open
  their title (a day with several releases moves the focus there instead of opening the first). It opens on the next
  release of the month (`ReleaseCalendar.openingDay`). **iPhone:** the day's picture replaces the coloured dots, and
  the day sheet shows each release's backdrop and kind.
- **Saga order:** picking an order focuses its first title with retries, as the rebuilt row did not exist yet.
- **The calendar is always reachable (2026-12-02).** It is an icon at the far right of the « Ma liste » title row on
  Apple TV and in the navigation bar on iPhone, shown with an empty list or no upcoming episode. It used to sit on the
  « Prochains épisodes » row, which only exists when an episode is announced.
- **Calendar, second pass (2026-12-02).** Apple TV: the button reads « Calendrier » beside its icon; a release day shows
  the picture alone with a chip behind its number (readable over any artwork), days without a release are bare numbers;
  the agenda gives the day, its count, and one card per release with a synopsis when known; an empty month says why and
  offers « Prochaine sortie »; « Aujourd'hui » only shows away from the current month. iPhone: tapping a day shows its
  cards under the weeks (the month stays in view) instead of a sheet over them; tapping it again puts them away.
- **Réglages: « left » always returns to the sections list.** The list is a full-height focus section: from a setting
  lower than its last entry nothing lay to the left at that height, so « left » did nothing (or opened the rail).

## Measured on the Apple TV 4K simulator (tvOS 27.2), 2026-12-01

| Route | Before | After |
|---|---|---|
| Ma liste, « up » from upcoming cards 1, 2, 3 | stays on the card 3 of 3 | reaches « Calendrier des sorties » 3 of 3 |
| Ma liste, 10 × « down » from the rail's Ma liste icon | leaves the rail at the last icon, walks the page | stays on the last icon |
| Ma liste, 10 × « up » in the rail | leaves the rail (from a page card) | stays on Accueil |
| Saga Star Wars, pick « Ordre de l'histoire » | focus back on « Ordre de sortie » | first title of the story order |
| Réglages, « left » from the pane's rows, 5 sections × 8 rows (route 16) | refused from the Extensions rows (below the list's last entry) | returns to the list every time |
| Full audit routes 1, 2, 3, 5, 9, 10, 11, 13 | — | no trap |

## Consequences

- The rail no longer depends on timings. A real Apple TV run is still the reference for swipe inertia: XCUIRemote
  presses arrows, it cannot swipe.
- Route 15 needs followed series with announced episodes (`-plaidDebugFollow`); on an account without them it fails
  on its first assertion instead of passing silently.
