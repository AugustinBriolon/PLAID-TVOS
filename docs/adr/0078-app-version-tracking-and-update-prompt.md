# 78. The admin console shows which build each app runs; the iPhone suggests the App Store update

Date: 2026-12-08

## Status

Accepted. Follows [ADR 0077](0077-plaidtv-com-public-domain.md) (plaidtv.com public domain).

## Context

The owner could not tell which build people run: the apps sent their device name and model, never their version, which
only reached the server inside bug reports. After the move to plaidtv.com, the question « who still runs a build that
calls the old host » has no answer either.

The backend runs on the Workers Free plan, where D1 writes are the first ceiling (ADR 0063), so tracking must not add a
write per request. Automatic updates are on by default on iPhone and Apple TV, so most devices update by themselves.

## Decision

- **Tracking.** The iPhone and Apple TV apps send `X-App-Version: ios 1.5 (202612090900)` (or `tvos …`) on the account,
  sync, pulse and device requests. `authenticate` stores it in `sessions.app_version`, with the host the device called
  in `sessions.api_host` (migration 0016), inside the last-seen write it already makes every five minutes; a version
  that differs from the stored one is written at once. A request without the header keeps the stored version. The
  value is cut to 40 characters of `[\w .()-]`.
- **Admin.** The accounts overview lists app sessions seen in the last 30 days grouped by version and old host; each
  device in an account shows its version. A session with no version is a build from before the header (« Ancienne
  version »), and one on `plaid-tv.pages.dev` a build from before plaidtv.com.
- **Prompt, iPhone only.** On foreground, at most once a day, the app asks Apple's public lookup API for the version on
  sale in the device's storefront. When it is newer than the running build, an alert offers « Mettre à jour » (App
  Store page) or « Plus tard ». The App Store is the only source: no version to set by hand, and no prompt for a build
  still in review. Only App Store installs ask (`AppTransaction.environment == .production`): on TestFlight,
  « Mettre à jour » would replace the tester's build with the store one, so TestFlight and Xcode builds never prompt,
  whatever their version.
- **Not done.** No forced update: a wrong minimum would lock every user out with no way back. No prompt on Apple TV,
  which updates itself and cannot open a product page as simply; revisit if the console shows late devices. The
  Samsung test app (ADR 0059) is out of scope.

## Consequences

- Only builds from this one on report their version or show the prompt; 1.3 (iPhone) and 1.4 (Apple TV) appear as
  « Ancienne version ».
- Migration `0016_session_app_version.sql` must be applied before the Worker that reads the new columns is deployed.
- The version is diagnostic data tied to the account, like the device model already stored: covered by « Other
  Diagnostic Data » in App Privacy, to confirm before the next submission.
- The iPhone calls `itunes.apple.com` at most once a day; nothing about the user is sent.
