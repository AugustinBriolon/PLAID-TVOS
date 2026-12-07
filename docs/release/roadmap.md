# Roadmap

What goes into the next versions. iPhone 1.2 and Apple TV 1.3 were submitted to App Review on 2026-11-27.

## Next update (iPhone 1.3, Apple TV 1.4)

### Update prompt (decided by the owner on 2026-11-27)

Viewers who stay on an old version keep bugs that are already fixed, and nothing tells them. The server cannot even
see which version a screen runs: the apps only send it with a report or a crash.

1. **Know who runs what.** Every request carries the build number (`X-Plaid-Build`) and the platform. The server stores
   it on the session only when it changes, like the device name (ADR 0063: one write per update, not per request).
   The admin portal shows how many screens run each version.
2. **Two levels, set by the server.** `/api/pulse` returns, per platform, `latest` and `minimum` build numbers, set
   from the admin portal after pressing Publish in App Store Connect (never before: a version still rolling out would
   prompt for an update the App Store does not offer yet).
   - Below `latest`: a discreet prompt « Une mise à jour de Plaid est disponible » with « Mettre à jour », shown once
     per version and dismissable. Apple TV: a card on the home page. iPhone: a banner.
   - Below `minimum`: a full screen « Mettez Plaid à jour pour continuer ». Only for a breaking change (incompatible
     server change, security fix), never for an ordinary release.
3. « Mettre à jour » opens the App Store page (app id 6834354595). Check on a real Apple TV that the App Store link
   opens there.
4. Do not query the App Store lookup API from the apps: it is cached, lags behind, and can show a version not yet
   published.
5. Tests: version comparison, once-per-version dismissal, blocking below `minimum`; backend test for the stored build
   and the pulse fields. ADR for the decision.

Limits: only versions that contain this code show the prompt. Viewers on iPhone 1.1 / Apple TV 1.2 and older rely on
automatic updates; email them if a fix matters. The server keeps answering old versions (legacy routes stay) so an old
app degrades without breaking.

### Already planned

- App Store page from `app-store-page.md` (name, subtitle, keywords, descriptions) and new iPhone/iPad screenshots.
- Apple TV home: going up or down between rows lands on the card the viewer left (focus audit 2026-11-27, design
  choice pending the owner's go).
- « Catalogue indisponible »: read the new `empty:r…:n…:i…` codes in `home_failed` events and find the cause.

## Later (owner's ideas, 2026-12-07)

- **Letterboxd history for the suggestions.** The export's `diary.csv` dates each viewing and `ratings.csv` gives each
  film's rating; the import keeps only « Déjà vu » and a liked/disliked opinion. Keep the watch date and the star
  rating per film so the recommender can weigh recent and highly rated films more than old, middling ones.
- **Rewind.** A yearly recap of what each profile watched (films, series, hours, top genres and people), built from the
  watch history and the imported Letterboxd dates. Needs the dates above first.
