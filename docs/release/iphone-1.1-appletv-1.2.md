# iPhone 1.1 and Apple TV 1.2: what to submit

Builds are uploaded. App Store Connect refuses a new version while the previous one is in review, so the store
versions are created once iPhone 1.0 and Apple TV 1.1 are released. Release type: manual.

## Release notes (fr-FR)

Written from `git log` since the build each store version shipped (Apple TV 1.1: build 202611222300), keeping only
what a viewer of that device can see. Rules, so App Review reads them as accurate (Guideline 2.3):

- the strongest change first: the store shows about three lines before « plus » ;
- every line can be checked in the build under review ;
- no third-party names (franchises, other services): the app does not own those marks (Guideline 5.2) ;
- nothing about the player ;
- nothing time-bound: the launch offer goes in the promotional text, which changes without review.

Apple TV 1.2 (set in App Store Connect on 2026-11-23):

> • Sagas : passez de l’ordre de sortie à l’ordre de l’histoire, séries et courts métrages compris.
> • Recherche : films, séries, acteurs, réalisateurs et studios en une seule saisie, avec des filtres.
> • « Déjà vu » : signalez ce que vous avez vu ailleurs, pour des suggestions plus justes.
> • Vos « J’aime » vous suivent sur tous vos écrans.
> • Cartes des plateformes et des studios redessinées.
> • Offres plus claires : Pro inclut 3 appareils Apple, Ultra des appareils illimités.

iPhone and iPad 1.1 (to set once the version exists):

> • Accueil enrichi : Top 10 du jour, plateformes de streaming, studios, sagas, films et séries primés.
> • Sagas : passez de l’ordre de sortie à l’ordre de l’histoire, séries et courts métrages compris.
> • Recherche : films, séries, acteurs, réalisateurs et studios en une seule saisie, avec des filtres.
> • « Déjà vu » et import de votre historique de films notés, pour des suggestions plus justes.
> • Téléchargements hors ligne pour les sources qui le permettent.
> • Offres plus claires : Pro inclut 3 appareils Apple, Ultra des appareils illimités.

Promotional text, both apps, set when the introductory offers below are created (170 characters at most):

> Offre de lancement : 7 jours gratuits sur les formules annuelles Pro et Ultra.

## Subscription descriptions (fr-FR, ADR 0036)

Edited in App Store Connect and submitted with these versions:

| Product | Description |
|---|---|
| `plaid.pro.monthly` | 3 profils, 3 appareils Apple et sync cloud. |
| `plaid.pro.yearly` | 3 profils, 3 appareils Apple et sync cloud, à l’année. |
| `plaid.ultra.monthly` | 6 profils, appareils illimités et sync cloud. |
| `plaid.ultra.yearly` | 6 profils, appareils illimités, sync cloud, à l’année. (55 characters at most: « et » became a comma.) |
| `plaid.ultra.lifetime` | Left as « Ultra à vie. »: it names no device count, so nothing is wrong. (Price: 149,99 € since 2026-11-23.) |

## Review notes, iPhone 1.1 addition

> Offline downloads are offered only for streams from extensions on an allowlist kept by Plaid (today only the
> "Plaid Démo" extension, Creative Commons films from the Blender Foundation). With the demo account: open
> Big Buck Bunny, ⋯ → Télécharger, then the source's « Télécharger » button. No other source can be downloaded.

## Launch offer (ADR 0039)

Create the free week on both yearly subscriptions when submitting (not before: the builds in review do not show it):

    asc subscriptions offers introductory create --subscription-id 6834356556 --all-territories --offer-duration ONE_WEEK --offer-mode FREE_TRIAL --number-of-periods 1
    asc subscriptions offers introductory create --subscription-id 6834356713 --all-territories --offer-duration ONE_WEEK --offer-mode FREE_TRIAL --number-of-periods 1

Then set the promotional text above on both versions: `asc localizations update --version VERSION_ID --locale fr-FR --promotional-text "…"`.

## Screenshots (iPhone and iPad 1.1)

`docs/release/screens-1.1/`: home, title page, search, profiles. Replace the 1.0 set once the 1.1 version exists
(`VERSION_ID` from `asc versions list`):

    asc screenshots upload --app 6834354595 --version-id VERSION_ID --locale fr-FR --path docs/release/screens-1.1/iphone --device-type APP_IPHONE_69 --replace --confirm
    asc screenshots upload --app 6834354595 --version-id VERSION_ID --locale fr-FR --path docs/release/screens-1.1/ipad --device-type APP_IPAD_PRO_3GEN_129 --replace --confirm

## Done

- 2026-11-23: Apple TV 1.1 released. Apple TV 1.2 submitted with build 202611232128, its notes, the promotional
  text, and new versions of the four subscriptions carrying the descriptions above (they go to review with it).
  The free week exists on both yearly plans in all 175 territories.
- 2026-11-24: that submission was withdrawn before review and Apple TV 1.2 resubmitted with build 202611240840,
  which adds the night's fixes (scrub previews no longer spend debrid unlocks, episode numbering of the add-ons,
  progress moved to it, « Voir la fiche », no profile upsell on Ultra, the new pricing page). Same notes and
  subscription versions.
- 2026-11-25: App Review rejected iPhone 1.0 (2.1(a)): on an iPad Air 11-inch (M3) the home showed
  « Chargement impossible » after its single round of TMDB requests failed. Fixed in 28da787 (TMDB's alternate
  host api.tmdb.org, two more attempts, « Réessayer », reload on foreground). The rejected version was renamed 1.1
  and resubmitted with build 202611251040, the 1.1 screenshots, the promotional text and review notes that open
  with the answer and carry the offline-download note. Being the app's first iOS version, it has no release notes.
- 2026-11-25, later: the owner saw the home error again on a first launch with build 202611251040. The version
  was withdrawn from review and resubmitted with build 202611251204 (ADR 0057: requests wait for connectivity,
  the home retries by itself, failures are reported with their reason), which also carries the report forms,
  crash diagnostics and funnel counts; App Privacy was updated first. Submission ae165c74 (the former empty draft).
- 2026-11-25, 12:47: swapped again for build 202611251242, which fills the home from TMDB's weekly trends when
  every catalog comes back empty (seen once on the owner's iPad). Submission 58086933.
- `APPLE_REJECT_SANDBOX=1` is not set yet: iPhone 1.0 is still in review and App Review buys in sandbox.

## Next version (approved by the owner on 2026-11-25)

Create iPhone 1.2 and Apple TV 1.3 right after both current versions are approved, with the builds that carry the
fixes of 2026-11-25 (detail pages ignore taps during the zoom back, home fallback, install counts), and apply the
App Store page of `app-store-page.md` as written: name « Plaid : films et séries », subtitle « Quoi regarder ce
soir ? », its keywords and descriptions. Retake the iPhone and iPad screenshots first.

## Steps

1. When both current versions are approved: set `APPLE_REJECT_SANDBOX=1`, release them.
2. `asc versions create --app 6834354595 --platform IOS --version 1.1 --release-type MANUAL` and the same for
   `TV_OS 1.2`; set the release notes above; edit the subscription descriptions.
3. Add the review note above to the iPhone version, attach the uploaded builds, submit.
