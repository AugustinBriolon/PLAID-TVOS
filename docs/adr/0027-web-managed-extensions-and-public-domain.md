# 27. Extensions managed on the web, one public domain

Date: 2026-11-13

## Status

Accepted. Supersedes [ADR 0005](0005-pin-protected-local-config-server.md).

## Context

- The app could add extensions three ways: a URL field in Réglages, a PIN-protected page served by the Apple TV on
  port 8080 (ADR 0005), and the web account portal. The portal already enforced the plan cap on the server.
- Sync only ever added remote extensions: one removed on the portal came back from the TV's next push.
- Free accounts have no cloud sync, so an extension added on the portal never reached their Apple TV.
- Two extensions were installed by default (`v3-channels.strem.io`, `opensubtitles-v3.strem.io`). Nothing used them:
  the catalog has no YouTube channel type since ADR 0026, and subtitles come from the files' embedded tracks.
- The app, the portal QR code and the API lived on `plaid-api.workers.dev`, a host named after the
  former project, while the App Store support URL is `plaid-tv.pages.dev`, a separate static copy that drifted.

## Decision

- **Extensions are managed only on the web portal.** On the Apple TV, Réglages → Extensions lists them and lets each
  profile turn them on or off. The URL field, the delete action and the local server
  (`ConfigServer`, `ConfigPortal`, `HTTPRequestParser`) are removed.
- **The app mirrors the account's list.** `CloudSyncEngine.refreshExtensions` reads `GET /api/account` on every sync,
  for every plan, and `ExtensionStore.mirror` replaces the local list. The app no longer pushes extensions.
- **No built-in extension.** The two retired URLs are stripped from storage on load and rejected by `mirror`.
- **One public origin.** The Pages project `plaid-tv` (`site/`) has a single Pages Function that forwards every request
  to the `plaid-api` Worker through a service binding. The portal, pairing QR code (built from the request origin),
  support, privacy and the API are all served at `https://plaid-tv.pages.dev`; `AuthService.defaultBaseURL` points there.
  The Worker answers `/support/` and `/privacy/` with a trailing slash, the form used in the App Store listing.
- The `workers.dev` host keeps working for builds already installed; it is no longer used by new builds.

- Amended 2026-11-29 (owner's request): the iPhone app adds and removes the account's extensions too, in Réglages ›
  Extensions (a URL field, swipe to delete). It calls the portal's routes (`POST`/`DELETE /api/account/addons`) with
  the session token, so the server still cleans URLs and caps them per plan, then mirrors the list as before. The Apple
  TV stays read-only. App Review risk (5.2.3): a field to add stream sources inside the app is more exposed than a list
  configured on the web; decide before the next App Store submission whether it ships there or stays in TestFlight.

## Consequences

- One place to add, remove and cap extensions; removals reach every Apple TV, including on the Free plan.
- A guest (no account) has no extension: the app is a catalog until the TV is paired. This is intentional.
- A guest who had added extensions in an older build loses them when signing in, since the account list wins.
- Deploy order matters: Worker first (trailing-slash routes), then `site/`, then ship a build that uses the new host.
- The support and privacy pages have one source, `backend/src/pages/legal.ts`; the hand-uploaded copy is replaced.
- App Review notes must say where extensions are configured; the feature is disclosed, not hidden.
- Renaming the product later means a custom domain on the Pages project and a new build (the host is in the binary).
