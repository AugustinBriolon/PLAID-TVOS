# TMDB: commercial API request (draft, to send by the owner)

TMDB's API Terms of Use (last updated 2023-10-20, read again 2026-12-08) make any use that earns revenue, « directly or
indirectly », a commercial use that needs a separate written agreement. Charging users a fee for an app that includes a
TMDB integration is one of their examples, and they set no threshold or exemption. Plaid sells Pro, Ultra and lifetime
plans, so it falls under it even though the plans pay for profiles, screens and sync rather than for TMDB data. The
developer FAQ (2025-10-07) says the same: commercial projects contact sales@themoviedb.org. Prices are not public.

Send from the owner's address to **sales@themoviedb.org**, subject « Commercial API Use », or through the form at
https://www.themoviedb.org/api-for-business. The FAQ asks for the country.

```
Subject: Commercial API Use — Plaid (Apple TV, iPhone, iPad)

Hello,

I build Plaid, a movie and TV discovery app for Apple TV, iPhone and iPad (https://plaidtv.com, App Store id
6834354595), developed as a solo project from France. Plaid uses the TMDB API for its catalog: search, title pages,
cast and crew, seasons and episodes, images, trending lists and watch providers. Every page credits TMDB.

The app is free to download. Optional subscriptions (Pro, Ultra, and a lifetime plan) add household profiles, more
screens and cloud sync; they do not sell access to TMDB data. As your terms treat a paid app with a TMDB integration
as commercial use, I would like to put a commercial agreement in place.

Usage today: a small audience (under 100 devices), requests made from each device with our API key (images from your CDN),
nothing resold or redistributed. To correct typos in search, the app ships a list of about 36,000 well-known title and
person names with a popularity score, rebuilt from your API at least every six months; I would like it covered too, or
to know how you want it handled.

Could you tell me which plan fits and its terms?

Thank you,
Augustin Briolon
Plaid — https://plaidtv.com
```

Before sending: check the device count in the admin console (Aperçu) and adjust « under 100 devices » (97 sessions
and 6 accounts on 2026-12-08). Record the answer and any agreement here and in `iphone-1.3-review-notes.md` (« Open with TMDB »), since
Apple can ask for it under guideline 5.2.2.

Still to do for the attribution (terms, section 3): show TMDB's logo, less prominent than Plaid's, next to the notice
in Réglages › À propos and on the product page. The logo files are on https://www.themoviedb.org/about/logos-attribution.
