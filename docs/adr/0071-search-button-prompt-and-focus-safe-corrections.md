# 71. A real button for the Ma liste search, a correction out of the focus path, and two iPhone gestures

Date: 2026-12-02

## Status

Accepted. Amends [ADR 0069](0069-explorable-calendar-ring-months-and-forgiving-search.md).

## Context

A design review of the previous changes found three weaknesses on Apple TV:

- The Ma liste search was a text field hidden under a hand-drawn capsule (opacity 0.02): fragile focus, no tested
  keyboard, doubtful for VoiceOver.
- The correction line of a misspelt search put « Rechercher « spiederman » » first in the focus path, before the
  filters and the results.
- The hint about the circle gesture was small, grey, at the bottom right, and shown on remotes without a clickpad.

The owner also asked, on iPhone, that tapping Recherche opens the search, and that tapping a date with a release opens
a half-height closable drawer.

## Decision

- **Ma liste search opens Apple's keyboard at once.** A first version put an alert (a prompt) before the keyboard: two
  clicks for one entry, which the owner rejected the day it shipped. `HeaderSearchField` is now the title-row capsule
  with the system text field over it, invisible (it takes the focus and the click), so a click opens Apple's own
  keyboard and « Terminé » keeps the text; the capsule paints the text and the focus. The page filters as the text
  follows the keyboard. The « × » beside it is 24 pt away: the focused field grows 6 % (14 pt each side) and used to
  cover it at 12 pt.
- **The correction is text, not a stop.** « Résultats pour « Spider-Man » » is plain text above the filters; the way back
  to the typed text is the last chip of the filter row. « down » from the keyboard still reaches a filter (route 18).
- **The ring hint is readable and relevant**: body size, secondary colour, under the month's name; shown the first three
  openings only, only when a remote with a clickpad is connected (`RemoteRingInput.isAvailable`), and never again once the
  circle has been used.
- **An episode opens its series on that episode.** From « Prochains épisodes » or the calendar, `EpisodeRoute` opens
  the title page with that season selected and the episode's card scrolled to (behind its neighbour, where a row's first
  card lands) and focused (retried: the row is lazy). A film opens its page. iPhone: the season only, not yet the card.
- **iPhone.** Tapping a day with a release opens a half-height drawer (medium and large detents, drag indicator, close
  button) with one full-width card per release, instead of a strip under the weeks. Choosing the Recherche tab raises a
  request that focuses the search field (`searchFocused`), so the keyboard opens.

## Measured on the simulators, 2026-12-02

| Route / check | Result |
|---|---|
| 17: focus the search field in the title row, click | Apple's keyboard opens at once, no alert; Menu closes it and the focus returns to the field |
| 19: click « New York Unité Spéciale S28E7 » in « Prochains épisodes » | the series page opens with « 7. Épisode 7 » focused, in its natural place in the row |
| 18: « Hunnger Game », « down » from the keyboard | the keyboard's second row, then the « Personnes » filter; « right » reaches « Rechercher « Hunnger Game » », « down » the results |
| 15: Ma liste title row and calendar days | unchanged, passes |
| iPhone: tap Recherche | the field takes focus and the keyboard opens |
| iPhone: tap a day with a release | half-height drawer, card full width, close button |

## Consequences

- The invisible system field is a trick the platform does not promise: if a tvOS release draws its field above ours, the
  capsule would show twice (route 17 would not catch it; a screenshot would).
- Not verified: typing a query with a real remote, the « × » clear of the focused field on screen (computed from the
  sizes, not seen), the circle gesture, and the Recherche tab on a device.
