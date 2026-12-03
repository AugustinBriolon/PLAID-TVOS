# 32. Focus audit with a scripted remote, and Menu leaves the app from the rail

Date: 2026-11-22

## Status

Accepted. Amends [ADR 0002](0002-unit-testing-with-swift-testing.md) (XCUITest was ruled out for functional tests;
it is now used for a navigation audit only) and restores the Menu rule of [ADR 0010](0010-custom-icon-rail-navigation.md).

## Context

- The owner reported that moving down with the remote sometimes leaves the focus stuck, mostly in Réglages,
  Profils, the player and Recherche; that the Profils page does not adapt to six profiles; and that pressing Menu
  repeatedly never leaves the app.
- Reading the code finds candidates, not proof. The focus engine decides from the frames on screen.

## Decision

- **A scripted remote on a real Apple TV.** `UITests/` is a separate XcodeGen project holding one UI-test bundle
  and **no app target** (ADR 0016); it drives the installed app with `XCUIRemote`. Fixed routes cover Réglages,
  Profils and the profile editor, Recherche, the player, Accueil, a title page and the Menu chain. After each
  arrow press the focused element is read; when it did not change, the other enabled elements on screen decide:
  `TRAP` (one lies straight that way), `OFFAXIS` (one lies that way but off the axis: to be judged), `EDGE`
  (nothing that way). Nothing destructive is ever selected (select is pressed only once the expected
  element or screen is checked); films are played as bare links, which leave no history; the editor is closed with
  Menu.
- **Fixes the audit asked for:**
  - Réglages → Compte: the action row and the plan row are full-width focus sections. "Gérer l'offre" sits at the
    far right, so "down" from "Synchroniser" or "Déconnexion" was refused.
  - Profils: the buttons under the cards are a full-width focus section ("down" from a card at either end was
    refused); the cards form one centred row sized from the slot count (`ProfileGridLayout`) instead of a
    four-column grid that wrapped five and six slots onto a second, left-aligned row.
  - Profile editor: every row is a full-width focus section; a new profile opens on "Enregistrer" (name and
    avatar are proposed), an edited one on its name.
  - Player: while the track panel is open the video surface and the transport buttons cannot take the focus
    (the surface, left focusable beside the panel, took it on a move between the two columns); the panel closes
    after 15 s without a move instead of 5. Menu closes it, as before.
  - Menu: the rail no longer catches it. Menu on a pushed screen goes back, on a page root opens the rail, in the
    rail leaves the app; moving right closes the rail.

## Measured on Apple TV HD (tvOS 26), 2026-11-22

| Route | Before | After |
|---|---|---|
| Réglages → Compte, "down" from Synchroniser | refused 6 of 6, "Gérer l'offre" unreachable | reaches "Gérer l'offre" |
| Profils, "down" from a card | refused from the first card of the second row | reaches "Gérer les profils" from every card (7 of 7) |
| Profils layout, 5 profiles + "Ajouter" | two rows (4 + 2), second one left-aligned | one centred row |
| Profile editor | not reached by the script | opens on "Enregistrer"; all four rows reachable up and down |
| Menu from a title page | still in the app after 8 presses (page ↔ rail loop) | left the app after 3 presses |
| Recherche | no trap (keyboard ↔ results both ways) | no trap |
| Player, film with one audio track and no subtitles | no trap | no trap |
| Player, track panel with 2 audio and 8 subtitle tracks: "right" from the audio column | lands on the video beside the panel; from there "down" refused 7 of 8 and "up" 11 of 11; only 3 of 9 subtitle rows reached | lands on the subtitles column; all 9 rows reached down and up |
| Player, "down" from the last audio row | leaves the open panel for the "Sous-titres" button under it | stays in the panel |
| Player, 10 subtitle tracks (Sintel) | not walked | all 11 rows reached down and up |

## Consequences

### Positive

- Focus problems are found and re-checked by a repeatable run, with a screenshot at every trap.
- The Apple TV screens can be seen without a tvOS simulator.

### Negative

- A full run takes 15 to 30 minutes on an Apple TV HD and occupies the television.
- The script presses discrete arrows: it shows which element the focus can reach from where, not the feel of a
  trackpad swipe with inertia.
- `OFFAXIS` and elements of a page hidden under a full-screen cover need a human reading (the home page's
  "Lecture" under the player is reported as a trap and is not one); the multi-track films are played as bare links
  from a debug launch argument and paused, so nothing reaches the profile's history; after the fix the Réglages route was re-run on the
  Compte page only (the other pages showed no trap before it and were not changed).
- Menu in the rail now leaves the app: closing the rail without choosing is done by moving right.

## Amendment (2026-12-02): every control must be reachable

The audit checked moves, not reachability: with one source in the picker, « left » towards « Actualiser » (bottom of
the sidebar, nothing facing the source) was logged as `OFFAXIS`, a note, and the button could not be reached at all
(owner report). Routes 20 and 21 now fail for any enabled control on screen the remote cannot be brought to
(`UNREACHABLE`): for each one the script steers towards it, the longer way first, as a viewer would. Run on Apple TV
Augustin: source picker (1, 4 and 40 sources), home, film and series pages, Ma liste, calendar, Réglages, search.

What it found and what was fixed:

- Source picker: each column is a focus section as tall as the screen, and the page opens on the first source (it
  opened on the first filter once the sidebar became a section).
- Calendar (ADR 0073): « left » from the list returned to the day facing the release on screen, not the day it came
  from, and « right » from a day entered the list on another day's release. Both now follow the day.

Extended the same day to what lies below the first screen and to the remaining pages: the script moves down and
checks what came on screen (up to four screens on the home page), and covers the Films and Séries tabs, Profils, the
paywall, a saga, and the paused player with its audio and subtitle panels. Thirteen pages pass on Apple TV Augustin.
It also found:

- Paywall: « Fermer », top right, could only be reached from the third offer. The header is a full-width focus
  section, so « up » from the billing periods reaches it.
- Award cards read « Oscar 2 026 » to VoiceOver: the year was formatted as a number.

Steering rules that turned false alarms into a usable check: a move is kept when it closes the gap to the control
or lands somewhere new (a list scrolls under a focus that stays in place), otherwise it is undone; being on a card
counts as being on what it holds; the player's controls are woken when they hide.

Limits: a page is followed down a fixed number of screens, not to its end; rows are checked for the cards on screen,
not for those further right; the rail is left to route 9.
