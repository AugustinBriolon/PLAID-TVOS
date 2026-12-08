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

## Not for the notes

- Episode numbering for series that TMDB splits differently now comes through our server (ADR 0079); nothing changes
  on screen. The source is still a third-party metadata service (5.2.2 risk unchanged, see « Open with TMDB » in
  `iphone-1.3-review-notes.md` for the open licensing questions).
