# iPhone 1.3: review notes to submit

The iPhone 1.3 store version does not exist yet. When it is created, paste the paragraph below into its App Review
notes, after the demo-account paragraph, and check the App Privacy answers are published first
(`docs/release/app-privacy.json`: Other Diagnostic Data). The same text is already in the TestFlight beta review
notes since 2026-11-29.

Before every submission, walk the demo account path (guideline 2.1): `PLAID_REVIEW_PASSWORD=… node scripts/check-review-account.mjs`
checks the demo extension, its four films, the sign-in and what the account holds, then signs out again; `npm test` in
`backend/` covers the same walkthrough offline.

Why (App Review gate, `.claude/CLAUDE.md`): builds from 202611282355 send each cast's diagnostic to the server
without anything on screen saying so (ADR 0060). Guideline 2.3.1 asks for such a feature to be described to the
reviewer, and 5.1.1 for the data to be declared.

> Cast diagnostics (iPhone/iPad): when playback is sent to a Chromecast (player > TV icon > Lire sur…) or as
> video to an AirPlay TV (player > AirPlay button, builds from 2026-12-04), the app
> records what its player and the TV report about that cast (device name and the other cast devices found on the
> network, the film's formats, errors, when the app goes to the background; source addresses cut to their
> domain) and sends it to our server when the cast ends, for signed-in accounts only, so we can fix casts that fail.
> It is declared as Other Diagnostic Data in App Privacy and in the privacy policy. The same log can be exported in
> Réglages > Lecture > Exporter le diagnostic du cast.

## AirPlay video (builds from 2026-11-30)

Why (App Review gate): the player now converts the film it plays so an AirPlay TV can show it (ADR 0060). Guideline
2.3.1 asks for new features to be described; 5.2.3 is about converting media from third-party sources, so the notes
say what is converted, for whom and that nothing is kept; 5.1.1 asks the local network purpose string to say why.

> AirPlay video (iPhone/iPad): when the viewer picks an AirPlay TV with the AirPlay button of Plaid's player, the
> film the viewer is already watching (from the viewer's own sources, as in the player) is rewrapped on the phone, as
> it plays, into a format AirPlay accepts, and the TV reads it from the phone over the local network. Nothing is
> saved: only the next two minutes and the last minute exist, in the app's temporary folder, and they are deleted when
> playback stops. There is no download or export. It can be turned off in Réglages > Lecture > Vidéo en AirPlay; off,
> AirPlay sends the sound only. The local network permission says so.

## Chromecast timeline (builds from 2026-12-05)

Why (App Review gate): a film sent to a Chromecast TV now uses the same rewrapped stream as AirPlay video, so the TV
shows the film's length and can seek, instead of a live programme. 2.3.1: described below. 2.5.1: the Cast link uses
Network.framework (TLS socket) and no SDK. 5.1.1: nothing new leaves the device; the cast diagnostic gains the TV's
answers. 5.2.3: same conversion as AirPlay video, nothing saved. The local network purpose string names both.

> Chromecast (iPhone/iPad, player > cast button > Lire sur): the film the viewer is already watching is sent to a
> Chromecast TV as the same rewrapped stream as AirPlay video, read by the TV from the phone over the local network,
> so the TV shows the film's timeline and its remote can pause and seek. Nothing is saved or downloaded: the
> temporary parts are deleted when playback stops.

## TV compatibility before casting (builds from 2026-12-05, iPhone and iPad)

Why (App Review gate): « Lire sur » now tells, before sending, whether each Chromecast TV can show the source
playing, and the iPhone source list gains quality, sound and per-TV filters. 2.3.1: described below. 5.1.1: what each
TV turned out to play is kept on the phone only (its announced id, name and model), never sent. 2.5.4: no background
change; the player keeps the screen awake while it is open. 2.1: checked against a simulated Chromecast.

> Lire sur (iPhone/iPad, player > cast button): under each Chromecast TV, a line says whether it can show the
> source playing (compatible, depends on the model, cannot). Choosing a TV that cannot show it opens a sheet that
> offers another source of the same film it can show, at the same moment, or to try anyway. Sources (film page >
> Sources): filters for quality, sound, French and the TV the film will play on.

## Source picker (builds from 2026-12-01, iPhone, iPad and Apple TV)

Why (App Review gate): the manual source picker now describes each source in plain words instead of its raw name.
Guideline 2.3.1 asks for product changes to be described. 5.2.3: the picker shows the viewer's own extension name,
never the site a source came from, and adds no download or conversion.

> Source picker (Lecture > Choisir une source): each source the viewer's own extensions return is now described in
> plain words (resolution and HDR, origin such as Blu-ray or web, sound, languages, subtitles, size) with filters by
> resolution and French audio. The reading happens on the device from the names the extensions already send; nothing
> new is sent off the device and nothing is downloaded.

## Playback and library features (builds from 2026-12-01, iPhone, iPad and Apple TV)

Why (App Review gate): ten viewer-facing changes, checked against the guidelines on 2026-12-01.
- 2.3.1: each is visible in the app and described below.
- 2.5.1: public APIs only.
  - Frame-rate matching uses AVDisplayManager and AVDisplayCriteria.
  - The system caption style uses MediaAccessibility.
  - Stream headers are passed as libVLC media options. AVFoundation's undocumented `AVURLAssetHTTPHeaderFieldsKey` was deliberately not used.
- 2.5.4: no new background mode.
- 5.1.1: nothing new leaves the device.
  - The profile code is a salted hash in the device's Keychain.
  - « Prochains épisodes » calls TMDB, like the title pages already do.
  - Extension subtitles are read from the viewer's own extensions, like their streams.
- 5.2.3: nothing is saved, converted or downloaded. A subtitle file from an extension is only shown during playback.

> Playback and library (Réglages > Lecture, Réglages > Métadonnées, track panel, profile editor, Ma liste):
>
> - **Next-episode countdown.** The viewer chooses the delay before the next episode starts during the credits (off, or 5 to 30 s).
> - **Subtitle offset.** Subtitles can be shifted earlier or later from the track panel, for the current film only.
> - **System caption style.** Subtitles can use the caption style set in the system's Accessibility settings.
> - **Frame-rate matching (Apple TV).** The TV switches to the film's frame rate when « Adapter au contenu » is on in the system settings.
> - **Extension subtitles.** When a film has no subtitle in the viewer's language, the player shows one offered by the viewer's own extensions.
> - **Same release for the next episode.** The next episode prefers a source from the same release as the one playing.
> - **Spoiler hiding.** « Masquer les spoilers » blurs episodes not started yet.
> - **Profile code.** A profile can be protected by a four-digit code, kept on this device only.
> - **Upcoming episodes.** Ma liste shows the next announced episodes of followed series, with dates from TMDB.

## Player buttons and extensions on the iPhone (builds from 2026-12-06)

Why (App Review gate, guidelines of 2026-10-16, checked 2026-12-06):
- 2.3.1: all three are visible in the app and described below.
- 2.5.2: an extension is a web address that lists streams, never code; adding one on the iPhone does what the web portal
  already did for the Apple TV.
- 5.1.1: nothing new is collected: the list of extensions is stored on the viewer's account, as when it was added on the
  website, and kept in the Keychain on each device.

> Player (iPhone, iPad and Apple TV): « Recommencer » now offers « Revenir à 23:14 » for a few seconds, so a tap by
> mistake costs nothing. « Épisode suivant » says which episode it opens (« Épisode suivant · S2:É5 ») and is not
> offered for an episode that has not aired yet. On the Apple TV the buttons give the focus back after a click.
>
> Extensions (iPhone/iPad, Réglages > Extensions): the viewer can add an extension's address to their account or remove one, with a
> swipe. Until now this was done on the website. Plaid ships with none; the demo account has Plaid Démo.

## Notifications: new episodes and Plaid events (builds from 2026-12-06, iPhone and iPad)

Why (App Review gate, guidelines of 2026-10-16, checked 2026-12-06):
- 2.3.1: visible in the app (Ma liste > bell > Notifications) and described below.
- 2.5.2: the event list is data (titles, dates, short texts), never code; nothing it contains can change the app.
- 4.5.4: notifications are not required to use the app. « Événements Plaid » is promotional, so it has its own switch,
  off by default, with the consent wording beside it, and is turned off on the same page (also linked from the system
  settings). Events are silent, passive, daytime only, at most three a week, and carry no link.
- 5.1.1: local notifications only. No push token or viewer data leaves the device; the event list is one public file
  fetched without an account. App Privacy is unchanged. The permission is asked when a switch is turned on.

> Notifications (iPhone/iPad, Ma liste > bell icon next to the calendar): every switch is off by default.
> « Notifications spéciales » comes first: « Événements Plaid » schedules, on the device, the occasional announcements
> the Plaid team publishes about a highly anticipated film or a popular series (at most three a week, silent, never at
> night). The wording under that switch is the consent. Then the automatic ones: « Nouveaux épisodes » schedules a local
> notification at 9:00 on the day an episode of a followed series comes out, and « Sorties de films » on the day a
> followed film is released (dates from TMDB); each followed series and film has its own switch below. Tapping any
> notification opens the title's page. Turning a switch off removes its pending notifications. To try them with the
> demo account, add a running series or an upcoming film to Ma liste first.

## Debrid clip, cast fixes and Letterboxd export (builds from 2026-12-07)

Why (App Review gate, guidelines read 2026-12-07):
- 2.1: unit tests pass (473, on an Apple TV HD); cast checked against the simulated Chromecast (H.264 passes on four
  profiles). No new screen without an exit.
- 2.3.1: each change is visible and described below; « Notifications » is now also a row in Réglages.
- 5.1.1: nothing new leaves the device. The Letterboxd zip is read on the phone; only TMDB searches by film title go
  out, as for the CSV import before. App Privacy is unchanged.
- 5.2.2: the export is the member's own data, which Letterboxd lets them download; no Letterboxd page is read. A
  watchlist sync that read the public page was removed before this build.

> Playback (iPhone, iPad and Apple TV): a source that plays a clip of a minute or two instead of the episode (a debrid
> service that has not fetched the file yet) is no longer counted as watched; the next source is tried, and when none
> is left the alert says so and offers « Réessayer ».
>
> Letterboxd (iPhone/iPad, Réglages > Letterboxd): « Importer l'export (.zip) » takes the zip Letterboxd sends from its
> settings (Import & Export > Export Your Data) and marks the films seen, with ratings and hearts as opinions; the
> watchlist is added to Ma liste. Nothing is removed from Ma liste.
>
> Réglages (iPhone/iPad) is grouped in fewer sections and has a « Notifications » row.

## Search and release calendar (builds from 2026-12-03, iPhone, iPad and Apple TV)

Why (App Review gate, guidelines of 2026-10-16, checked 2026-12-03):
- 2.3.1: both are visible in the app and described below.
- 2.5.2: the spelling list is data shipped in the app, not code; nothing is downloaded to change the app.
- 5.1.1: nothing new leaves the device. The typed query goes to TMDB, as it already did. Whether an episode was
  watched is read from the profile's own history, on the device.
- 5.2.2: titles, names, dates and pictures come from TMDB, as on the title pages. See « Open with TMDB » below.

> Search (Recherche tab): results are shown as rows, films first, then series, then the works of a person or studio
> the query names, people and studios; each row has « Voir tout » on its title line, which opens the full list. A misspelt query
> (« hunnger game ») is corrected against a list of well-known titles and names shipped in the app, and the page says
> which query was understood, with a button to search the typed text as is. The correction happens on the device.
>
> Release calendar (Ma liste > Calendrier): a month of the release dates of the titles the viewer follows (their
> list and the series they are watching), with the month's releases listed by day. A release opens the title's page;
> an episode opens the series on that season. Releases already watched on this profile carry a check. Dates come
> from TMDB. The calendar only shows dates and plays nothing; reminders are described above.

## Open with TMDB (owner decision, before any external or App Store submission)

Read on 2026-12-03 from TMDB's API Terms of Use (last updated 2023-10-20) and FAQ:

- **Commercial use.** The free API licence does not cover commercial use, and charging users for an app that uses
  TMDB is given as an example of it; that needs a separate written agreement (sales@themoviedb.org, subject
  « Commercial API Use », or themoviedb.org/api-for-business). Plaid has paid plans and no such agreement is recorded
  in this repository. This predates the search index and concerns the whole app; Apple can ask for the authorisation
  under 5.2.2.
- **The shipped spelling list** (`Sources/Resources/SearchIndex.tsv`, 35,925 names with a popularity number). The
  terms forbid caching TMDB information for longer than six months and making derivatives of TMDB content, and list
  « collecting data sets containing TMDB Content » as a commercial use. A list shipped in the app is not named, but
  falls under those words. Until it is covered by an agreement: rebuild it before every release
  (`python3 -I scripts/search-index/build.py`; the release script warns when it is older than five months), and
  mention it when writing to TMDB. Removing it brings back « Aucun résultat » on a typo in the middle of a word
  (ADR 0070).
- **Attribution.** The apps show « Ce produit utilise l’API TMDB sans être approuvé ni certifié par TMDB. » in
  Réglages > À propos, which is the FAQ's wording and placement. The API terms ask for a slightly longer notice
  (« uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB ») shown prominently,
  and for the TMDB logo: check both when the agreement is discussed.
