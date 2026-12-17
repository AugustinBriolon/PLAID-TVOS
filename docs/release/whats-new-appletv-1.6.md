# What's New: Apple TV 1.6 (fr-FR), and the App Review gate for Apple TV 1.6 / iPhone 1.4.1

Drafted 2026-12-09 from the commits that touch the Apple TV app after the build in review for 1.5 (main b27157f):
4bf144c, ee1e34e, 53b2620, 0bcb6c9, d7bc80f, 47c8857. The AirPlay commits (19170eb, bd055d7, 25f7ca3, 925bf24) only act
on the iPhone (the Apple TV never sends AirPlay); they ship in iPhone 1.4.1. App Store Connect refuses a new version
while 1.5 is in review: create 1.6 once 1.5 is approved or released.

Every line must be checkable in the build sent (Guideline 2.3.1). Verified so far:
- Menu burst (4bf144c): `testRoute20MenuBurstStaysInTheApp` passed on the tvOS simulator and on the owner's
  Apple TV HD « Apple TV Augustin » (2026-12-09). Not run on « Séjour »: the UI-test runner's wildcard profile lacks it.
- « Lire sur… » outcome (ee1e34e): unit and Worker tests; server live; not yet seen end to end.
- Foreground sync (0bcb6c9): unit test; not yet seen with one account on two screens.
- TMDB logo (47c8857): check it in Réglages › À propos on the Apple TV before keeping the line.

```
Nouveautés
• « Lire sur… » : l'Apple TV indique à l'iPhone si la lecture a bien démarré ; en cas d'échec, l'iPhone reprend la lecture et vous dit pourquoi.
• Votre liste et votre progression se mettent à jour quand vous revenez dans Plaid, sans avoir à relancer l'app.
• Réglages › À propos : logo et mention de TMDB.

Corrections
• Appuyer plusieurs fois très vite sur le bouton retour ne ferme plus Plaid : il revient à Accueil avant de quitter l'app.
```

## App Review gate (guidelines last updated 2026-10-16, read 2026-12-09)

| Change | Guideline | Verdict | Why |
|---|---|---|---|
| Menu leaves only from a settled rail on Accueil (ADR 0082) | 2.1, HIG | Pass | Menu still leaves the app from the top level, as tvOS expects; a reviewer pressing Menu repeatedly reaches the Home screen through Accueil. |
| « Lire sur… » outcome (ADR 0084) | 2.3.1(a), 5.1.1 | Risk, fixed | New data sent off the device: whether playback started and the error message shown, kept one hour at most, tied to the account. Covered by « Other Diagnostic Data » for app functionality (`app-privacy.json`, nothing to republish). The privacy policy now names it (`legal.ts`, deploy the Worker before submitting). Describe it in the review notes (paragraph below). |
| Foreground sync | 2.5.4, 5.1.1 | Pass | Runs when the app becomes active, not in the background; sends the same list and progress as before, more promptly. |
| Home failure codes | 5.1.1 | Pass | Same anonymous « échec de chargement avec un code de cause » event, already in the policy and App Privacy; the code now also names the failing host and the system's error number. |
| TMDB logo and notice | 5.2.1 | Pass | Required by TMDB's API terms; uses their supplied logo. |

No new permission, background mode, purchase or third party. Lifetime Ultra is 149,99 € on the web since 2026-12-09,
the same as the App Store price: nothing to change in App Store Connect.

Review notes paragraph (Apple TV 1.6 and iPhone 1.4.1):

> « Lire sur… » (play on another screen of the account): the Apple TV now tells the server whether playback of a
> handed-over title started or failed, with the error message it showed. The iPhone reads it and, on a failure, keeps
> playing and shows « La TV n'a pas pu lire : … » instead of closing its player. This status is kept one hour at most,
> is declared as Other Diagnostic Data (app functionality) and is named in the privacy policy. To see it: with the
> demo account signed in on an iPhone and an Apple TV, play a title on the iPhone, open « Lire sur » and pick the
> Apple TV.

## App Review gate for the 2026-12-10 changes (guidelines last updated 2026-10-16, read 2026-12-10)

Apple TV 1.6 and iPhone 1.5 builds from main ae37e6f (ADR 0090).

| Change | Guideline | Verdict | Why |
|---|---|---|---|
| Sources ranked by the preferred audio language | 2.1, 5.1.1 | Pass | Ordering only, on the device; the language preference already existed and never leaves the device. |
| Series resume with the last episode's choice | 5.1.1 | Pass | Stored with the other playback choices in the profile's local library, not synced, not sent. |
| « Choisir une source » in a series' « Plus » | 2.1 | Pass | Same picker as the episode card's long press. |
| Subtitles above the controls (picture scaled) | 2.5.1 | Pass | SwiftUI scale on the video view; libVLC's private vout variables were rejected for this reason. |
| Skip pill focus ring, lost focus back to the page | 2.1, 2.4.3 | Pass | Remote navigation unchanged; the rail and Menu routes passed on the owner's Apple TV HD (Route15 cut by the device link, not an assertion). |

No new permission, background mode, network call, purchase or data kind. Store notes for these versions should
mention the language-first source choice and the series resume (2.3.1).

Before upload: the Apple TV Menu test on the owner's device (memory « Menu burst device check »), the demo account
path (`node scripts/check-review-account.mjs`), deploy the Worker for the privacy policy line, then TestFlight to the
external group.

## App Review gate for the 2026-12-17 changes (guidelines last updated 2026-10-16, read 2026-12-17)

Apple TV 1.6 and iPhone 1.5 builds from main 36b335b (ADR 0099).

| Change | Guideline | Verdict | Why |
|---|---|---|---|
| Going back from a resumed title shows its page (both apps) | 2.1, 2.5.9 | Pass | Ordinary navigation; Menu still reaches Accueil, then leaves the app. |
| Where a series resumes, history kept for titles in progress | 5.1.1 | Pass | Same progress rows as before, on the device and in the account; no new kind of data. |
| Player controls hide after 5 s | 2.1, 2.4.3 | Pass | Any press brings them back; they stay while paused and with VoiceOver on a button. |
| Changed behaviour to describe | 2.3.1(a) | Risk, fixed | Paragraph in `next-version-review-notes.md`. |

No new permission, background mode, network host, purchase or data kind.

What's New lines:

- Quitter une lecture reprise ramène sur la fiche du film ou de la série.
- Les séries reprennent toujours au bon épisode.
- Sur Apple TV, les commandes du lecteur disparaissent après 5 secondes.
