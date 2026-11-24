# 53. Sync push sends only changed rows

Date: 2026-11-24

## Status

Accepted.

## Context

- Every push (after each edit, and at each sync) sent the whole household: every profile, progress row, My List
  item, like and tombstone of every profile, ~85 KB for a small library. The Worker then upserts all of it
  (ADR 0052), which costs CPU on Workers Free and grows with the library.
- The server merges by timestamps, so resending an unchanged row is useless.

## Decision

- `PushDelta` keeps, per account, a fingerprint (SHA-256 of the row's JSON with sorted keys) of every row as of the
  last successful push. The next push only sends rows whose fingerprint changed or that are new.
- Nothing is recorded when a push fails, so its rows go again next time. A push with nothing to send is skipped.
- A full push goes out at least once every 7 days, at the first push and after an account change, so a server
  restored from a backup gets every row back.
- Signing out clears the fingerprints. Profiles deleted locally are always reported, as before.
- The server contract is unchanged: older app builds keep sending everything and keep working.

## Consequences

- A typical push carries a few rows instead of the whole library, and an idle sync sends nothing.
- Rows changed by a pull are sent back once (their fingerprint changed): harmless, the server keeps the newest.
- Something lost on the server between two full pushes stays missing for up to 7 days.
