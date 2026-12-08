# App Store page: proposal (fr-FR)

Draft of 2026-11-25 for the first update after iPhone 1.1 and Apple TV 1.2 are approved. Name, subtitle, keywords and
description cannot change while a version is in review; they go with the next version. The promotional text can
change at any time.

No search-volume data was available when this was written: the keywords are reasoned, not measured. Check them in App
Store Connect's search terms report (Analytics → Sources) a few weeks after launch and swap the weakest.

## Rules followed

- The name, subtitle and keywords are what the App Store searches; a word in one of them is never repeated in another.
- No third-party name in the name, subtitle or keywords (Guideline 2.3.7): no streaming service, no other app.
- Only the first lines of the description show before « plus »: they carry what makes Plaid different.
- The legal blocks of the current description stay as they are (extensions, subscriptions, terms, TMDB notice).

## Fields

| Field | Today | Proposed | Length |
|---|---|---|---|
| Name (both apps) | Plaid | Plaid : films et séries | 23 / 30 |
| Subtitle (both apps) | Le cinéma du foyer | Quoi regarder ce soir ? | 23 / 30 |
| Keywords, iPhone/iPad | films,séries,bande-annonce,profils,reprise,sagas,récompenses,acteurs,ma liste,famille,iPad | cinéma,watchlist,suivi,streaming,saga,bande annonce,acteur,oscar,sortie,famille,profil,top 10,ipad | 98 / 100 |
| Keywords, Apple TV | … ,top shelf | cinéma,watchlist,suivi,streaming,saga,bande annonce,acteur,oscar,sortie,famille,profil,top 10,salon | 99 / 100 |
| Promotional text | Offre de lancement : 7 jours gratuits sur les formules annuelles Pro et Ultra. | unchanged | 78 / 170 |

Why:

- « films » and « séries » move into the name, the field the App Store weighs most; that frees ten characters of
  keywords.
- « Quoi regarder ce soir ? » is the question people type; « Le cinéma du foyer » describes nobody's search.
- Dropped keywords: « ma liste », « reprise », « récompenses » (rarely searched), « films », « séries » (now in the
  name). Added: « watchlist », « suivi », « streaming », « oscar », « sortie », « top 10 », « cinéma ».

## Description, iPhone and iPad

```
Vous ne savez pas quoi regarder ce soir ? Plaid vous propose les films et séries du moment, et retient où vous en êtes, sur votre iPhone, votre iPad et votre Apple TV.

• Trouvez : Top 10 du jour, films et séries populaires par genre, sorties récentes, et une recherche qui comprend les titres, les acteurs, les réalisateurs et les studios.
• Choisissez : fiches détaillées avec casting, saisons, épisodes, bande-annonce et les plateformes de streaming où regarder chaque titre.
• Explorez : sagas dans l'ordre de sortie ou de l'histoire, films et séries primés, filmographies des acteurs.
• Recevez des suggestions : vos « J'aime », vos titres déjà vus et l'historique de films que vous importez affinent « Pourrait vous plaire ».
• Partagez : un profil par membre du foyer, chacun avec sa liste et sa progression.
• Reprenez : avec Pro ou Ultra, votre progression et votre liste vous suivent d'un écran à l'autre.

Extensions de lecture (optionnelles) : vous pouvez relier vos propres sources vidéo grâce à une extension que vous configurez vous-même depuis votre espace compte. Plaid n'héberge ni ne fournit aucun contenu vidéo. Utilisez uniquement des sources auxquelles vous avez légalement accès.

Abonnements Plaid Pro et Ultra (mensuels ou annuels, renouvellement automatique) : plus de profils, plus d'écrans et la synchronisation cloud du foyer. Le paiement est débité sur votre compte Apple ; l'abonnement se renouvelle sauf annulation au moins 24 h avant la fin de la période, depuis les réglages de votre compte Apple.

Conditions d'utilisation : https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Confidentialité : https://plaidtv.com/privacy/

Données films et séries fournies par TMDB. Ce produit utilise TMDB et les API de TMDB, sans être approuvé, certifié ni autrement validé par TMDB. Disponibilités sur les plateformes : JustWatch.
```

## Description, Apple TV

Same text, with these three lines instead (the history import only exists on iPhone and iPad, and every line must be
checkable in the build under review):

```
Vous ne savez pas quoi regarder ce soir ? Plaid transforme votre Apple TV en salle de cinéma du foyer : les films et séries du moment, et la lecture qui reprend où vous en étiez.
```

```
• Recevez des suggestions : vos « J'aime » et vos titres déjà vus affinent « Pourrait vous plaire ».
```

```
• Reprenez : vos titres en cours s'affichent sur l'écran d'accueil (Top Shelf), et avec Pro ou Ultra la lecture continue d'une Apple TV à l'autre.
```

## Screenshots

The iPhone and iPad sets (`screens-1.1/`) predate the trending fallback, the sagas reading order and the new search.
Retake them for the next version: home with the Top 10, a saga page, a title page, search, profiles.
