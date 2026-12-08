# What's New: iPhone 1.4.1 (fr-FR)

Drafted 2026-12-08 from the iPhone commits after the build in review for 1.4 (202612081759, main b27157f):
d7bc80f, 47c8857, 925bf24, 19170eb, bd055d7, 25f7ca3. Apple TV is not concerned (no tvOS change in these commits).
Decision (owner, 2026-12-08): let 1.4 finish review and release it, then ship these fixes as 1.4.1. App Store Connect
refuses a new version while 1.4 is in review, so the 1.4.1 version is created once 1.4 is approved or released.

Every line must be checkable in the build sent (Guideline 2.3.1):

- Verified on the owner's Samsung QLED 2023: the two AirPlay fixes.
- Not yet verified on a TV by this draft's author: subtitles over AirPlay (19170eb, text tracks only, not PGS).
  Check it before keeping that line.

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
