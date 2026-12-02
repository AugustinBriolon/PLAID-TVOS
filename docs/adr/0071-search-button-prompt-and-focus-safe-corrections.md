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

- **Ma liste search = a button and the system's text prompt.** `HeaderSearchField` is a `HeaderControlStyle` button
  showing the text searched (or the prompt); a click opens an alert with a text field and « Annuler » / « Rechercher ».
  Focus, the keyboard and VoiceOver are the platform's own. The filter applies when « Rechercher » is chosen, not
  letter by letter: on Apple TV the keyboard is full screen anyway.
- **The correction is text, not a stop.** « Résultats pour « Spider-Man » » is plain text above the filters; the way back
  to the typed text is the last chip of the filter row. « down » from the keyboard still reaches a filter (route 18).
- **The ring hint is readable and relevant**: body size, secondary colour, under the month's name; shown the first three
  openings only, only when a remote with a clickpad is connected (`RemoteRingInput.isAvailable`), and never again once the
  circle has been used.
- **iPhone.** Tapping a day with a release opens a half-height drawer (medium and large detents, drag indicator, close
  button) with one full-width card per release, instead of a strip under the weeks. Choosing the Recherche tab raises a
  request that focuses the search field (`searchFocused`), so the keyboard opens.

## Measured on the simulators, 2026-12-02

| Route / check | Result |
|---|---|
| 17: focus the search button in the title row, click | the system prompt opens; Menu closes it and the focus returns to the button |
| 18: « Hunnger Game », « down » from the keyboard | the keyboard's second row, then the « Personnes » filter; « right » reaches « Rechercher « Hunnger Game » », « down » the results |
| 15: Ma liste title row and calendar days | unchanged, passes |
| iPhone: tap Recherche | the field takes focus and the keyboard opens |
| iPhone: tap a day with a release | half-height drawer, card full width, close button |

## Consequences

- The Ma liste search no longer filters while typing.
- The system prompt is the one tvOS draws: its look is not ours to change.
- Not verified: typing a query in the prompt with a real remote, the circle gesture, and the Recherche tab on a device.
