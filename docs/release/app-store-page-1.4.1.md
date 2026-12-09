# App Store page for iPhone 1.4.1: « Plaid TV » (fr-FR)

Drafted 2026-12-09 on the owner's decision to sign the store page as « Plaid TV », like plaidtv.com (ADR 0081). Why:
the AEO baseline (`docs/aeo-audit-2026-12-08.md` §5) found answer engines confusing « Plaid » with Plaid Inc., an
open-source media server named PLAID, Pledd and Plaud; the App Store page is the only source they quote for the app.

Updated 2026-12-09 with the entity line that names extensions (brief D1, ADR 0087): « Plaid TV, l'app films et séries
avec extensions pour Apple TV, iPhone et iPad. » It opens the promotional text and both descriptions, and extensions
get their own bullet, so the store page and plaidtv.com say the same thing in the same words.

Applied 2026-12-09: the promotional text below is live on iPhone 1.4 and Apple TV 1.5 (fr-FR, set with
`asc localizations update --promotional-text`; it needs no review). The other fields wait for a new version.

**Moved to iPhone 1.5 (owner, 2026-12-09):** iPhone 1.4.1 was already in review with the name, subtitle and an earlier
description; its promotional text was switched to the extensions line, the rest stays for 1.5. When creating iPhone 1.5
(and Apple TV 1.6), paste the descriptions and keywords below, and say in the review notes how to reach the Creative
Commons demo extension, since the description now names extensions.

Not sent: App Store Connect refuses a new version while iPhone 1.4 is in review. Apply when the 1.4.1 version exists.

## What changes where

- **Name and subtitle belong to the app record (App Info), shared by iPhone and Apple TV.** They change on both pages
  once the App Info goes through review with 1.4.1. Only an app version submission carries them.
- Keywords, description and promotional text are per platform and per version. The Apple TV page keeps its current
  text until Apple TV 1.6; its proposed text is below for that version.
- The app's name on the home screen (`CFBundleDisplayName`) stays « Plaid »: no build change.

## Fields

| Field | Live today | 1.4.1 | Length |
|---|---|---|---|
| Name (both apps) | Plaid | Plaid TV : films et séries | 26 / 30 |
| Subtitle (both apps) | Le cinéma du foyer | Quoi regarder ce soir ? | 23 / 30 |
| Keywords, iPhone/iPad | films,séries,bande-annonce,profils,reprise,sagas,récompenses,acteurs,ma liste,famille,iPad | extension,mkv,watchlist,suivi,calendrier,épisode,streaming,saga,acteur,sortie,famille,profil,ipad | 97 / 100 |
| Keywords, Apple TV (1.6) | … ,top shelf | extension,mkv,watchlist,suivi,calendrier,épisode,streaming,saga,acteur,sortie,famille,profil,salon | 98 / 100 |
| Promotional text (any time) | Offre de lancement : 7 jours gratuits sur les formules annuelles Pro et Ultra. | Plaid TV, l'app films et séries avec extensions pour Apple TV, iPhone et iPad. Offre de lancement : 7 jours gratuits sur les formules annuelles Pro et Ultra. | 157 / 170 |

Subtitle alternatives, if the owner prefers to put extensions in the subtitle (it weighs more in App Store search than
the keywords field):

| Subtitle | Length | Keywords that go with it (no word of name or subtitle repeated) |
|---|---|---|
| Quoi regarder ce soir ? (recommended) | 23 / 30 | as in the table above |
| Extensions, sagas, calendrier | 29 / 30 | iPhone: lecteur,mkv,watchlist,suivi,épisode,streaming,top 10,cinéma,acteur,sortie,famille,profil,ipad (93); Apple TV: same with salon instead of ipad (94) |
| Vos sources sur grand écran | 27 / 30 | as in the table above |

« Quoi regarder ce soir ? » stays recommended: it answers the question most people open the app with; « extension »
is covered by the keywords field and the first line of each description. « add-on » is kept out of every field (ADR
0026: not app vocabulary; it also reads as the piracy-add-on query App Review watches).

Rules checked: no word of the name or subtitle repeated in the keywords; no other app or service named in the name,
subtitle or keywords (Guideline 2.3.7: no « TV Time », no streaming brands); every line of the descriptions is
checkable in the 1.4.1 build (2.3.1). Keywords are reasoned, not measured: check App Store Connect's search terms report
a few weeks after release.

## Description, iPhone and iPad

```
Plaid TV, l'app films et séries avec extensions pour Apple TV, iPhone et iPad. Elle vous dit quoi regarder ce soir, où le regarder et quand sortent les prochains épisodes de vos séries, avec un profil par membre du foyer.

• Trouvez : Top 10 du jour, films et séries populaires par genre, et une recherche qui comprend les titres, les acteurs et les studios, même avec une faute de frappe.
• Choisissez : fiches détaillées avec casting, saisons, épisodes, bande-annonce et les plateformes de streaming où regarder chaque titre.
• Suivez vos séries : « Prochains épisodes », calendrier des sorties et rappel le jour de la sortie, titre par titre.
• Explorez : sagas dans l'ordre de sortie ou de l'histoire, films et séries primés, filmographies des acteurs.
• Lisez vos sources : ajoutez vos extensions depuis votre espace compte ou les réglages de l'app. Plaid TV les interroge en même temps, choisit la meilleure source et lit le MKV, le son DTS et les sous-titres intégrés.
• Partagez : un profil par membre du foyer, avec sa liste, sa progression et un code à quatre chiffres si besoin.
• Reprenez : votre progression et Ma liste vous suivent entre iPhone, iPad et Apple TV avec un compte Plaid TV.
• Sur la TV : envoyez le film en AirPlay avec l'image et les sous-titres choisis.

Extensions de lecture (optionnelles) : vous pouvez relier vos propres sources vidéo grâce à une extension que vous configurez vous-même depuis votre espace compte. Plaid TV n'héberge ni ne fournit aucun contenu vidéo. Utilisez uniquement des sources auxquelles vous avez légalement accès.

Abonnements Plaid Pro et Ultra (mensuels ou annuels, renouvellement automatique) : plus de profils, plus d'écrans et la synchronisation cloud du foyer. Le paiement est débité sur votre compte Apple ; l'abonnement se renouvelle sauf annulation au moins 24 h avant la fin de la période, depuis les réglages de votre compte Apple.

Conditions d'utilisation : https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Confidentialité : https://plaidtv.com/privacy/

Données films et séries fournies par TMDB. Ce produit utilise TMDB et les API de TMDB, sans être approuvé, certifié ni autrement validé par TMDB. Disponibilités sur les plateformes : JustWatch.
```

Changed from the live text: first sentence is the entity line, with extensions; a « Lisez vos sources » bullet says
what extensions do (every claim in README §Scope: parallel lookup, ranking, MKV/DTS/embedded subtitles via libVLC, adding
from the portal or the iPhone settings); series
follow-up (calendar, reminders) and AirPlay picture + subtitles added (both in the 1.4.1 build, verified on the owner's
QLED); privacy URL on plaidtv.com; TMDB notice as the API terms ask (same wording as the apps since d7bc80f). The
extensions and subscription paragraphs are unchanged apart from the name.

## Description, Apple TV (for Apple TV 1.6, not 1.4.1)

```
Plaid TV, l'app films et séries avec extensions pour Apple TV, iPhone et iPad. Sur votre Apple TV : les films et séries du moment, où les regarder, et la lecture qui reprend où vous en étiez.

• Trouvez : Top 10 du jour, films et séries populaires par genre, et une recherche qui comprend les fautes de frappe.
• Choisissez : fiches détaillées avec casting, saisons, épisodes, bande-annonce et les plateformes de streaming où regarder chaque titre.
• Suivez vos séries : « Prochains épisodes » et calendrier des sorties, mois par mois.
• Explorez : sagas dans l'ordre de sortie ou de l'histoire, films et séries primés, filmographies des acteurs.
• Lisez vos sources : vos extensions, ajoutées depuis votre espace compte, arrivent sur l'Apple TV. Plaid TV choisit la meilleure source que votre écran sait lire et lit le MKV, le son DTS et TrueHD et les sous-titres intégrés, à la fréquence d'images du film.
• Partagez : un profil par membre du foyer, avec sa liste, sa progression et un code à quatre chiffres si besoin.
• Reprenez : la lecture continue d'une Apple TV à l'autre, et vos titres en cours s'affichent sur l'écran d'accueil (Top Shelf).

Extensions de lecture (optionnelles) : vous pouvez relier vos propres sources vidéo grâce à une extension que vous configurez vous-même depuis votre espace compte. Plaid TV n'héberge ni ne fournit aucun contenu vidéo. Utilisez uniquement des sources auxquelles vous avez légalement accès.

Abonnements Plaid Pro et Ultra (mensuels ou annuels, renouvellement automatique) : plus de profils, plus d'Apple TV et la synchronisation cloud du foyer. Le paiement est débité sur votre compte Apple ; l'abonnement se renouvelle sauf annulation au moins 24 h avant la fin de la période, depuis les réglages de votre compte Apple.

Conditions d'utilisation : https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Confidentialité : https://plaidtv.com/privacy/

Données films et séries fournies par TMDB. Ce produit utilise TMDB et les API de TMDB, sans être approuvé, certifié ni autrement validé par TMDB. Disponibilités sur les plateformes : JustWatch.
```

## Applying it (once the 1.4.1 version exists)

```bash
asc localizations update --help   # check the flags of the installed asc first
```

Name and subtitle go on the editable App Info (`asc apps info list --app 6834354595`), the rest on the 1.4.1 iOS
version localization (fr-FR). The promotional text can be set at once on the live version, if the owner wants the
entity line before 1.4.1.
