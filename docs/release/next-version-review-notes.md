# Next versions (after iPhone 1.3 / Apple TV 1.4): review notes to submit

For the store versions that follow iPhone 1.3 and Apple TV 1.4 (still in App Review on 2026-12-08). Paste the quoted
paragraphs into each version's App Review notes, after the demo-account paragraph: all of them for iPhone/iPad, the ones
marked Apple TV for the Apple TV version. The same changes are in TestFlight builds iOS 202612081631 and tvOS
202612081639 (beta review approved on 2026-12-08).

Before submitting:
- Walk the demo account path (guideline 2.1): `PLAID_REVIEW_PASSWORD=… node scripts/check-review-account.mjs`. It now
  checks against `https://app.plaidtv.com` (from the work Mac, whose proxy blocks that domain, add
  `PLAID_API=https://plaid-tv.pages.dev`).
- In App Store Connect › App Information, set the Privacy Policy URL to `https://plaidtv.com/privacy/` on the new
  version (it can only change with a new version); support and marketing URLs to `https://plaidtv.com/support/` and
  `https://plaidtv.com/`.
- App Privacy is already published for these builds (2026-12-08: Other Diagnostic Data for app functionality and
  analytics, `docs/release/app-privacy.json`).

## New address: plaidtv.com (iPhone, iPad and Apple TV)

Why (App Review gate, guidelines of 2026-10-16): 2.1 asks for working URLs and a live back end; the address in the
apps, the privacy policy and the account portal changed (ADR 0077). The old address still answers.

> Plaid's website moved to https://plaidtv.com (privacy policy: https://plaidtv.com/privacy/, support:
> https://plaidtv.com/support/) and the account portal to https://app.plaidtv.com, which the apps now talk to. The
> previous address keeps working and sends people to the new ones, so nothing changes for the demo account.

## App version and update suggestion (iPhone, iPad and Apple TV)

Why: 2.3.1 asks for every new feature to be described, and the update suggestion cannot appear during review; 5.1.1
asks for the data to be declared (ADR 0078). No guideline forbids suggesting an update; nothing is forced (3.2.2(x)).

> App version: signed-in apps now tell our server which version they run (for example « ios 1.4 (2026…) »), stored
> with the device in the account's device list so we can see who still runs an old build and help them. It is
> declared as Other Diagnostic Data in App Privacy and named in the privacy policy.
>
> Update suggestion (iPhone/iPad only): when the App Store sells a newer version than the one installed, the app shows
> « Nouvelle version disponible » with « Mettre à jour » (opens Plaid's App Store page) and « Plus tard », at most once
> a day. The version comes from Apple's public lookup; nothing about the viewer is sent. It never shows in TestFlight
> or review builds (only App Store installs), and the app stays fully usable either way: there is no forced update.

## Seen titles fade (iPhone, iPad and Apple TV)

Why: 2.3.1, a visible change described for the reviewer (ADR 0080). Nothing new leaves the device.

> Posters of films and series the profile has already seen (finished, marked « Déjà vu », or imported from Letterboxd)
> fade in rows and grids, with a check in their corner; on Apple TV the focused poster is shown whole. It can be
> turned off: Réglages › « Griser les titres vus » (iPhone/iPad), Réglages › Métadonnées › « Griser les titres vus »
> (Apple TV). To try it with the demo account, mark a film « Déjà vu » (Apple TV: long press on its poster; iPhone:
> the « … » menu of its page) and go back to the home screen.

## Chromecast keeps playing when the iPhone locks (iPhone/iPad)

Why: 2.5.4, the `audio` background mode, already declared, now also keeps a film going to a Chromecast (ADR 0060,
amendment of 2026-12-14); 2.3.1, a behaviour a reviewer cannot see is written here. Nothing new leaves the device.

> When a film is sent to a Chromecast (« Lire sur… »), the iPhone converts it and serves it to the TV over the local
> network. The app keeps doing so while the iPhone is locked or another app is in front, using the audio background
> mode: the film's sound plays on the TV, and the lock screen shows the film with its play, pause and skip controls.
> It stops when the film is brought back to the phone or the player is closed.

Before pasting: on a real iPhone, cast a film to a Chromecast, lock the phone for five minutes, and check that the
TV keeps playing and that the report has no `process frozen` line.

## Subtitles on a Chromecast (iPhone/iPad)

Why: 2.3.1, a visible change described for the reviewer (ADR 0060). Nothing new leaves the device: the subtitle
lines go from the phone to the TV on the local network, as the film already does.

> When a film is sent to a Chromecast (« Lire sur… »), the subtitles chosen in the player now show on the TV. On a TV
> that plays the film in compatible mode, the « Audio et sous-titres » panel says that this TV does not receive them.

## « Lire sur… » lists the Apple TVs on this Wi-Fi (iPhone/iPad)

Why: 5.1.1, the app now also looks for `_airplay._tcp` on the local network, under the permission and purpose string
it already has (ADR 0060, amendment of 2026-12-17). What it finds stays on the device.

> « Lire sur… » now lists only the Apple TVs of the account that are on the same Wi-Fi as the iPhone.

## Subtitles of any track on a Chromecast (iPhone/iPad)

Why: 2.3.1, a visible change described for the reviewer (ADR 0060). Nothing new leaves the device: Blu-ray subtitle
pictures are read as text on the iPhone with Apple's Vision framework, and the lines go to the TV on the local
network as before.

> When a film is sent to a Chromecast, the subtitles chosen in the player now reach the TV whatever their kind:
> subtitle pictures from Blu-ray releases are read as text on the iPhone, with Apple's text recognition, before they
> go to the TV.

## Picture in Picture (iPhone/iPad)

Why: 2.3.1, a new visible feature described for the reviewer; 2.5.4, it uses the `audio` background mode already
declared, as Apple's Picture in Picture requires (ADR 0094). Nothing new leaves the device. Trailers still open in
the YouTube app and are never played in Plaid, so they never go to the window (5.2.2, 5.2.3).

Before pasting: on a real iPhone with the demo account, check the window on a « Plaid Démo » film: it opens from the
button and when leaving the app, plays, pauses, and returns to the player.

> Picture in Picture: while a film plays, leaving Plaid (or the « Image dans l'image » button at the top of the
> player) puts the film in the system window, so it keeps playing over other apps; tapping « back to the app » in
> the window returns to the player at the same moment, and closing the window pauses the film. To try it with the
> demo account, play a « Plaid Démo » film (Creative Commons) and go to the Home screen. Trailers are never played
> in Plaid and never go to the window.

## Going back from a resumed title (iPhone/iPad and Apple TV)

Why: 2.3.1, a changed behaviour described for the reviewer (ADR 0099). Nothing new leaves the device.

> Resuming: a title started from « Reprendre la lecture » now opens over its own page, so leaving the player shows
> that page, and going back again returns to the home. On a series, « Lecture » names and plays the next episode to
> watch. On Apple TV the player's controls hide after 5 seconds without a press.

## Not for the notes

- Episode numbering for series that TMDB splits differently now comes through our server (ADR 0079); nothing changes
  on screen. The source is still a third-party metadata service (5.2.2 risk unchanged, see « Open with TMDB » in
  `iphone-1.3-review-notes.md` for the open licensing questions).

## Connect an Apple TV from the iPhone, with the camera (iPhone/iPad and Apple TV)

Why: 5.1.1, a new permission (camera) with its purpose string; 2.3.1, a new feature described; 2.1, the reviewer can
reach it with the demo account (ADR 0098). No new kind of data leaves the device: the 4-digit code was already sent
by the web portal, and camera frames are read on the device and never stored or sent. App Privacy is unchanged.

> Connect an Apple TV: on Apple TV, « Se connecter » shows a QR code and a 4-digit code. On iPhone/iPad, signed in
> with the demo account, open Réglages › « Connecter une Apple TV », type the 4 digits or tap « Scanner le QR code ».
> The app names the Apple TV and the account, and « Approuver » signs the TV in (« Refuser » cancels it). The camera
> is used only on that screen, only after the tap, to read that QR code: images stay on the device, the address in
> the QR is never opened, and typing the code works without the camera.

## Reduced player and faster pages (iPhone and iPad; faster pages on Apple TV too)

Why (App Review gate of 2026-12-19, guidelines of 2026-10-16): 2.3.1 asks for new features to be described. 2.5.4:
the sound of a film goes on in the background, which the `audio` mode is for. 5.1.1: nothing new leaves the device;
the saved home page is the public catalog, kept in the app's caches.

> The player can be reduced to a bar above the tab bar (the chevron at the top left of the player, or a swipe down):
> the film goes on, on the device or on the TV it is cast to, while the viewer browses the app; a tap on the bar opens
> the player again. Starting another title then asks « Remplacer la lecture en cours ? » first. On launch the app
> shows the home page of the previous launch at once (when less than a day old) and replaces it as soon as the
> catalog answers.
