# 29. Plaid: new identity and fresh records

Date: 2026-11-13

## Status

Accepted. Supersedes the "V" mark of [ADR 0017](0017-v-brand-mark-on-flat-background.md).

## Context

The app shipped under three earlier names and its identifiers still carried them: the bundle id, App Group and
keychain services, the Xcode target, type names compiled into the binary, the backend Worker, database and domain.
The owner wanted a clean restart under a new name, as the only user, with no data to keep.

## Decision

- **Name:** Plaid. Display name "Plaid", App Store name "Plaid" (or "Plaid TV" if the name is taken).
- **Identifiers:** bundle `com.h6245.plaid` (+ `.topshelf`, `.tests`), App Group `group.com.h6245.plaid`, URL scheme
  `plaid://`, keychain services and defaults keys `plaid.*` / `com.h6245.plaid.*`, product ids `plaid.*`, pairing
  codes `PLAID-1234`. Xcode project, target and scheme `Plaid`.
- **Neutral type names** (they are in the binary's metadata): `MediaProviding`, `MediaService`, `MediaServiceError`,
  `ExtensionStore`.
- **No legacy code:** every migration from earlier installs (keychain services, defaults keys, extension lists) is
  removed; a fresh install starts empty.
- **Backend:** Worker `plaid-api` with `workers_dev = false`, reachable only through the Pages project `plaid-tv`
  (`https://plaid-tv.pages.dev`); new empty D1 database `plaid-db`. Passwords are stored as PBKDF2-SHA256 with a
  random salt per password (`pbkdf2$<iterations>$<salt>$<hash>`), checked in constant time.
- **Brand:** a television outline and stand in white, crossed by one red thread that leaves the frame on both sides
  (back: flat near-black, middle: screen, front: thread, so the thread floats in the tvOS parallax).
- **Guard:** `scripts/check-user-facing-terms.sh` fails if any binary in the app bundle contains a former name.
- **App Store:** a new app record. Its review notes name the earlier rejected submission and what changed.

## Consequences

- Existing installs, accounts, purchases and TestFlight builds of the earlier app do not carry over.
- First-time subscriptions need new product ids; Apple never reuses the earlier ones.
- Deploy order: D1 create + schema, Worker secrets, Worker, Pages project, then a build pointing to the new domain.
