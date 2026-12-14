# 92. A title page with no extension offers the way to get one, and is counted

Date: 2026-12-14

## Status

Accepted. Amends ADR 0027 (extensions managed on the web) on how the apps point to it; nothing it allows changes.

## Context

- Production, 2026-11-25 to 12-14 (`docs/audit/product-audit-2026-12-14.md`): 31 iPhone installs never signed in;
  3 played a title, none saw the paywall. The only idea a viewer sent asked to manage extensions in the app.
- A guest (no account) has no extension by design (ADR 0027). Its title pages said « Aucune extension active :
  ajoutez-en depuis votre espace compte » with no button, to someone who has no account. A signed-in iPhone could
  already add one (ADR 0027 amendment, 2026-11-29), but only from Réglages › Extensions, which the page did not name.
- The funnel did not see this wall: `play_failed` `no_ext` is sent only when « Lecture » is pressed, and the page
  hides « Lecture » when there is no extension.

## Decision

- **iPhone and iPad.** Under the sentence, a button: « Créer un compte ou se connecter » for a guest (the sign-in
  screen), « Ajouter une extension » once signed in (Réglages › Extensions in a sheet, the same screen and routes).
  The guest sentence says what an extension is for: « Plaid lit les titres depuis vos propres extensions, liées à
  votre compte. Créez-en un pour en ajouter. »
- **Apple TV.** The main action of such a page becomes « Connecter un compte » (the pairing sheet) or « Ajouter une
  extension » (a QR code to `<portal host>/#extensions`, the portal's Extensions page). The trailer moves into
  « Plus ». The TV still never adds an extension itself.
- **Measured once per install.** The first time a title page shows « no extension », the app sends `play-failed`
  with the code `no_ext:detail` (a flag in `UserDefaults` keeps it to one per install). No Worker change.

## Consequences

- The funnel shows how many installs meet the wall, next to how many play: the N2 bet's denominator.
- Plaid still provides no source (guideline 5.2.3). This removes dead ends; it does not tell a viewer where to find
  an extension, so it cannot by itself bring most guests to a first play. The own-media bet in the roadmap is what
  would.
- App Review: nothing new is reachable. The iPhone screen and routes already shipped; the TV's QR code leads to the
  same portal page as the existing pairing and support codes. Mention the button in the review notes.
