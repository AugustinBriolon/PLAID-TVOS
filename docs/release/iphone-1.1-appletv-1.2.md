# iPhone 1.1 and Apple TV 1.2: what to submit

Builds are uploaded. App Store Connect refuses a new version while the previous one is in review, so the store
versions are created once iPhone 1.0 and Apple TV 1.1 are released. Release type: manual.

## Release notes (fr-FR)

iPhone and iPad 1.1:

> • Téléchargements hors ligne pour les sources qui le permettent, comme l'extension de démonstration Creative Commons.
> • Offres plus claires : Pro inclut 3 appareils Apple, Ultra des appareils illimités ; le site compte n'est plus limité.
> • Corrections et améliorations.

Apple TV 1.2:

> • Offres plus claires : Pro inclut 3 appareils Apple (Apple TV, iPhone, iPad), Ultra des appareils illimités.
> • Corrections et améliorations.

## Subscription descriptions (fr-FR, ADR 0036)

Edited in App Store Connect and submitted with these versions:

| Product | Description |
|---|---|
| `plaid.pro.monthly` | 3 profils, 3 appareils Apple et sync cloud. |
| `plaid.pro.yearly` | 3 profils, 3 appareils Apple et sync cloud, à l’année. |
| `plaid.ultra.monthly` | 6 profils, appareils illimités et sync cloud. |
| `plaid.ultra.yearly` | 6 profils, appareils illimités et sync cloud, à l’année. |
| `plaid.ultra.lifetime` | Ultra à vie : 6 profils, appareils illimités et sync cloud. (Price: 149,99 € since 2026-11-23.) |

## Review notes, iPhone 1.1 addition

> Offline downloads are offered only for streams from extensions on an allowlist kept by Plaid (today only the
> "Plaid Démo" extension, Creative Commons films from the Blender Foundation). With the demo account: open
> Big Buck Bunny, ⋯ → Télécharger, then the source's « Télécharger » button. No other source can be downloaded.

## Steps

1. When both current versions are approved: set `APPLE_REJECT_SANDBOX=1`, release them.
2. `asc versions create --app 6834354595 --platform IOS --version 1.1 --release-type MANUAL` and the same for
   `TV_OS 1.2`; set the release notes above; edit the subscription descriptions.
3. Add the review note above to the iPhone version, attach the uploaded builds, submit.
