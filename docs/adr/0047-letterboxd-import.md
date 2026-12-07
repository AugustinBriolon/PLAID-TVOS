# 47. Letterboxd import

Date: 2026-11-23

## Status

Accepted.

## Context

- The owner asked to connect Letterboxd so that what a profile logged there shapes "Pourrait vous plaire".
- Letterboxd's API is private, open on invitation only. Two public doors exist: each member's diary as an RSS feed
  (`letterboxd.com/<username>/rss/`), about the last fifty films with their TMDB id, rating and heart; and the
  account's data export, CSV files with every film by name and year, no TMDB id.

## Decision

- iPhone settings get a « Letterboxd » page per profile: a username, « Importer mon journal » (the feed), and
  « Importer un export complet » (the CSV files picked in Files).
- The feed is read again at launch when a username is set and the last read is older than six hours. No password,
  no account link: the profile must be public.
- Each film found becomes « Déjà vu » (ADR 0045). A heart or 4 stars and more gives « J'aime », 2 stars or less
  « Je n'aime pas ». An opinion already given in Plaid is kept; a film already seen stays as it is.
- Feed films carry their TMDB id. CSV films are matched by TMDB's search on their name, keeping the result of the same
  year; the page says how many could not be matched.
- What the import writes is ordinary library data: it syncs to the Apple TV like any « Déjà vu » or opinion. The
  username stays on the iPhone.

### Update 2026-12-07: the whole export

- The feed stops at about fifty films, and the CSV import only read the files picked one by one: owners missed films,
  ratings and hearts. The page now takes the export's **zip** as Letterboxd sends it (loose CSV files still work).
  `ZipArchive` reads it with Apple's Compression framework: stored and deflated entries, no ZIP64.
- `diary.csv`, `watched.csv`, `reviews.csv`, `ratings.csv` and `likes/films.csv` are merged into one entry per film:
  a heart in any file stays, `ratings.csv` gives the current rating. `deleted/` and `orphaned/` are left out.
- A film without a same-year TMDB result matches one a year apart (festival year against release year).
- Film details are fetched twenty at a time: a whole history at once drew TMDB's rate limit, counted as not found.
- `watchlist.csv` goes to Ma liste without asking, except films already seen. Nothing is ever removed from Ma liste,
  and nothing goes back to Letterboxd: it has no public write API, so the sync is one way.
- Letterboxd's public pages past the first answer 403 to apps: reading the full history from the username alone is
  not possible.
- Each imported film keeps its viewing date (the diary's « Watched Date », the latest rewatch, else the day it was
  logged; the feed's `letterboxd:watchedDate`): its « Déjà vu » and its opinion are stored at that date instead of
  the import's. The suggestions then see a film watched in 2016 as old, and a liked title's weight halves every two
  years, never below a recent watch's (`Recommender.likedWeight(givenAt:now:)`). A later « Rewind » reads the same
  dates. Sync is unchanged: the newest write still wins, so a title unmarked on another screen after its Letterboxd
  date stays unmarked.
- Following the watchlist from the username was tried and removed the same day: Letterboxd has no watchlist feed, and
  reading its page breaks Letterboxd's terms (§6.11, no scraper or automated extraction) and guideline 5.2.2. The
  watchlist comes from the export zip only.

## Options considered

### Option A: public feed plus CSV export (chosen)

- Pros: works today for any public profile; the export covers the whole history once.
- Cons: the feed only shows recent films; the CSV needs a few manual steps.

### Option B: Letterboxd's API

- Pros: full history and live updates.
- Cons: not available without an invitation.

### Option C: sign in with the member's Letterboxd password and scrape their pages

- Pros: private profiles.
- Cons: handling a third party's password, fragile scraping, likely against their terms.

## Consequences

### Positive

- A Letterboxd user teaches the suggestions everything they logged, in one tap.

### Negative

- Private profiles can only use the CSV import. A film logged under a title TMDB knows differently may be missed.

### Neutral

- Apple TV has no Letterboxd page: typing a username with a remote is poor, and the data syncs from the iPhone.

## References

- [ADR 0045](0045-seen-titles.md)
