# 62. A profile can have its own extensions

Date: 2026-11-26

## Status

Accepted. Extends ADR 0027 (extensions are managed on the web portal).

## Context

- Extensions belonged to the account: every profile on every screen went through the same provider accounts.
- A household gave a profile to someone watching elsewhere. When both watched at once, the provider behind their
  shared extensions refused the second address (« Unexpected provider response »): most debrid services allow one
  address at a time. Deleting that profile made playback work again.

## Decision

- New table `profile_addons` (migration 0013, nothing else changed): a profile's own extensions, by lowercase
  profile id. `POST`/`DELETE /api/account/addons` take an optional `profileId`, which must be one of the account's
  profiles. `/api/account` and `/api/sync/pull` return `profileAddons`. Deleting a profile deletes its list.
- A profile with its own list uses only it; a profile without one keeps the household's list, so nothing changes for
  households that never use it.
- The portal's Extensions page offers « Foyer » and each profile when the account has two or more.
- The apps keep both lists in the Keychain (they embed provider keys) and show the active profile's.

## Consequences

- Someone watching elsewhere can bring their own provider account on their profile instead of a separate Plaid
  account.
- Profiles reach the server only with cloud sync (Pro and Ultra); a Free account has one profile anyway.
- Deploy order: run migration 0013 before deploying the Worker, or adding and listing extensions fails.
