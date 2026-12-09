# What's New: iPhone 1.4.1 (fr-FR)

Drafted 2026-12-08 from the iPhone commits after the build in review for 1.4 (202612081759, main b27157f):
d7bc80f, 47c8857, 925bf24, 19170eb, bd055d7, 25f7ca3. Apple TV is not concerned (no tvOS change in these commits).
Decision (owner, 2026-12-08): let 1.4 finish review and release it, then ship these fixes as 1.4.1. App Store Connect
refuses a new version while 1.4 is in review, so the 1.4.1 version is created once 1.4 is approved or released.

Every line must be checkable in the build sent (Guideline 2.3.1):

- Verified on the owner's Samsung QLED 2023: the two AirPlay fixes.
- Verified on the owner's Samsung QLED 2023 on 2026-12-09 with the iPhone UI test (`UITests/MobileSources`,
  202b5b9): French, then English, then no subtitles, in sync with the picture. Text tracks only, not PGS.

```
Nouveautés
• AirPlay : les sous-titres choisis dans le lecteur s'affichent aussi sur la TV (sous-titres texte).

Corrections
• AirPlay : l'image s'affiche sur la TV même quand elle était choisie avant de lancer le film. Auparavant, seul le son y arrivait.
• AirPlay : changer de langue ou de sous-titres reprend le film là où il en était, au lieu de repartir du début.
• Réglages › À propos : logo et mention de TMDB.
```

Before upload: `scripts/cast-sim` matrix on the iPhone 18 simulator, the App Review gate of `.claude/CLAUDE.md`
(no new data collected: the cast report now names the failing host, already covered by « Other Diagnostic Data »),
then a TestFlight build to the external group.

## Added on 2026-12-09 (same 1.4.1)

Commits after the draft above, all checkable in a 1.4.1 build: ee1e34e (« Lire sur… » outcome), 0bcb6c9 (sync on
return to the foreground), 53b2620 (home failure codes, nothing visible). The server side of « Lire sur… » is live
since 2026-12-08 (migration 0017, Worker b89cebf2); it only shows once the Apple TV runs 1.6.

Not verified on a screen yet: the « La TV n'a pas pu lire » line needs Apple TV 1.6 and a real failed hand-over.
Keep that line only if 1.4.1 ships after Apple TV 1.6 or together with it; otherwise move it to the next version.

```
Nouveautés
• « Lire sur… » : si l'Apple TV n'arrive pas à lire le titre, l'iPhone reprend la lecture et vous dit pourquoi, au lieu de fermer le lecteur.
• Votre liste et votre progression se mettent à jour quand vous revenez dans Plaid, sans avoir à relancer l'app.
```

App Review gate for these three commits: see `whats-new-appletv-1.6.md` (same changes, same verdicts).

## cast-sim matrix, 2026-12-09 on main 0bcb6c9 (iPhone 18 Pro Max simulator, CAST_SIM_PROXY_PAC on the work network)

| Film | chromecast-3 | google-tv | android-tv | chromecast-ultra |
|---|---|---|---|---|
| H.264 1080p + AC-3 5.1 | pass | pass | pass | pass |
| HEVC 4K Main 10 + TrueHD + AC-3 | load refused | pass | pass | pass |

The chromecast-3 refusal is the device's limit, not a regression: a 3rd generation Chromecast decodes neither HEVC nor
4K (shaka 4032, `hvc1.2.4.L150.90 2160p`), the phone keeps playing, as tester « Sarah » reported on 2026-12-07. The same
run on fe7ccbe (the TestFlight build of 2026-12-08 23:29) refuses identically. Not a blocker. AirPlay is not covered by
cast-sim: verified on the owner's QLED instead (see above).

Store page for 1.4.1 (name « Plaid TV : films et séries », subtitle, keywords, descriptions): `app-store-page-1.4.1.md`.

## Sent 2026-12-09

Build 202612090929 (main d89174a) submitted 08:36 UTC with release AFTER_APPROVAL; also in « Testeurs externes » (beta review waiting). Review notes: NEW IN 1.4.1 (store name, AirPlay, « Lire sur… » outcome, foreground refresh, TMDB). The « Lire sur… » outcome line stays out of What's New until Apple TV 1.6 ships.
