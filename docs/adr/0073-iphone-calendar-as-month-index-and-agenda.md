# 73. The iPhone calendar is a compact month over a list of releases

Date: 2026-12-02

## Status

Accepted. Supersedes the iPhone parts of [ADR 0068](0068-rail-from-focus-failures-and-picture-calendar.md),
[0069](0069-explorable-calendar-ring-months-and-forgiving-search.md) and
[0071](0071-search-button-prompt-and-focus-safe-corrections.md) (pictures in the day cells, the day drawer). The Apple TV
calendar is unchanged and will be aligned on this one once the owner has validated it.

## Context

The owner asked for a clean design and a complete rethink of the iPhone calendar. The previous one scrolled weeks without
end, drew a small picture in each day cell and opened a drawer per day: three layers (grid, thumbnails, sheet over a
sheet) for a handful of releases a month, most cells empty, and nothing readable without tapping.

## Decision

- **Two parts, one job each.** On top, the month as an index: day numbers, a dot under each day with a release, today
  in the accent colour. Under it, the month's releases as a list grouped by day (« Demain », « Dimanche 6 décembre »), each
  with its picture, name and episode. The list is readable at once; nothing is hidden behind a tap.
- **The month drives the list.** Tapping a day with a release selects it (white disc) and scrolls the list to it. Days
  without a release are quieter and do not respond: there is nothing to show for them.
- **One month at a time**: arrows, or a swipe across the month. The list opens on the next release, those already out
  above it and dimmed. « Aujourd'hui » appears only away from the current month. The month's name changes at once;
  the months are the pages of a paged scroll view (`scrollTargetBehavior(.paging)`), as in Apple's Calendar: the month
  follows the finger, keeps its momentum, springs back from a short drag, and the arrows turn the same pages. A first
  version slid the grid only once the finger was lifted; the owner asked for the real thing. The list under it fades,
  and the pages are as tall as the month on screen has weeks.
- **Past releases are not dimmed; watched ones carry a check**: the owner wants last month as readable as this one.
  A watched episode or film wears the white check over its picture, the same mark as the series' episode list
  (`WatchedMark`). `LibraryStore.isWatched(_: CalendarEntry)` matches an episode by title, season and number, because
  its progress id depends on the add-on that played it.
- **Paging stays inside a frame**: the releases are grouped once into `ReleaseCalendar.Index` when they change, not
  on every read. Measured on three long series (2,100 episodes, `CalendarPerformanceTests`, optimised build): the data
  work of one body went from 12 ms (over the 8.3 ms of a 120 Hz frame, so every page turn dropped frames) to 3 µs;
  the index costs 3 ms once. Month pages are `Equatable`, so selecting a day redraws only its month, and the watched
  releases are one set read per body instead of a scan of the history per row. The Apple TV calendar, which
  regrouped the releases for each of its 42 days on every focus move, reads the same index.
- **The Apple TV calendar follows the same model** (2026-12-02, after the owner validated the iPhone one): the month
  is the index (numbers and dots, no picture tiles; today in the accent colour, the focused day in a white disc), the
  month's releases are the list beside it, grouped by day. Focusing a day brings its releases to the top of the list;
  clicking it moves the focus into them. Past releases are not desaturated and watched ones carry the check of the
  series' episode list (`WatchedBadge`). Every day still takes focus and the ring still turns the months (ADR 0069);
  the « Sortie suivante » button of a free day is gone, the list already shows what comes next.
- **« Reprendre la lecture » is kept between reads**: Home asks `LibraryStore.continueWatching()` twice on every focus
  move; with a full history that was 0.15 ms each on a Mac, now a cached answer dropped when the progress changes.
- **An empty month is not a dead end**: it says so and offers « Prochaine sortie ».
- **A release opens its page**; an episode opens the series on its season (`OpenTitleAction` takes a season).
- **Search « Voir tout » pages lose their emblem** (the magnifier in a box on Apple TV): a search has no brand to show.

## Verified on the iPhone 17 simulator, 2026-12-02

- December with five followed series: dots on 1, 6, 8, 13, 20, 27; the list opens on Sunday 6 (the next release).
- Tapping 13: the disc moves to 13 and the list scrolls to « Dimanche 13 décembre ».

## Consequences

- The endless week scroll is gone on iPhone; `ReleaseCalendar.weeks`, `arrowTarget`, `titleMonth` and `monthRange` are
  no longer used by a view (their tests stay until the Apple TV calendar is aligned, then they are removed or reused).
- Not verified: the swipe across the month, an empty month, opening a release, iPad, and large text sizes.
