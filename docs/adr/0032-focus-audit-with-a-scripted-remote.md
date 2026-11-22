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
  (nothing that way). Nothing destructive is ever selected; the editor is closed with Menu.
- **Fixes the audit asked for:**
  - Réglages → Compte: the action row and the plan row are full-width focus sections. "Gérer l'offre" sits at the
    far right, so "down" from "Synchroniser" or "Déconnexion" was refused.
  - Profils: the buttons under the cards are a full-width focus section ("down" from a card at either end was
    refused); the cards form one centred row sized from the slot count (`ProfileGridLayout`) instead of a
    four-column grid that wrapped five and six slots onto a second, left-aligned row.
  - Profile editor: every row is a full-width focus section; a new profile opens on "Enregistrer" (name and
    avatar are proposed), an edited one on its name.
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
| Player | no trap | no trap |

## Consequences

### Positive

- Focus problems are found and re-checked by a repeatable run, with a screenshot at every trap.
- The Apple TV screens can be seen without a tvOS simulator.

### Negative

- A full run takes 15 to 30 minutes on an Apple TV HD and occupies the television.
- The script presses discrete arrows: it shows which element the focus can reach from where, not the feel of a
  trackpad swipe with inertia.
- `OFFAXIS` and elements of a page hidden under a full-screen cover need a human reading; the player route only
  exercised a film with one audio track and no subtitles; after the fix the Réglages route was re-run on the
  Compte page only (the other pages showed no trap before it and were not changed).
- Menu in the rail now leaves the app: closing the rail without choosing is done by moving right.
