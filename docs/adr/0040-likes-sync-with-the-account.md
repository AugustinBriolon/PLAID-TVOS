# 40. Likes and dislikes sync with the account

Date: 2026-11-23

## Status

Accepted. Changes part of [ADR 0031](0031-local-recommendations-from-watch-history.md): opinions no longer stay on
one device.

## Context

- « J'aime » / « Je n'aime pas » feed "Pourrait vous plaire" (ADR 0031) but stayed on the screen where they were given:
  a dislike on the iPhone did not reach the Apple TV.
- Ma liste and progress already sync per profile (Pro and Ultra), with tombstones for removals.

## Decision

- One row per account, profile and title (`title_feedback`, migration 0008): `liked`, `disliked`, or no value when
  the opinion was withdrawn, plus the title and the time of the write. The newest write wins, on the server and on
  each screen (`LibraryStore.mergedFeedback`), so a withdrawal travels like an opinion.
- Each screen keeps the time of its withdrawals (`StorageKey.withdrawnFeedback`) and pushes every profile's opinions;
  the pull applies them to the active profile and to the others stored on the device.
- An opinion counts as a library change, so it is pushed like Ma liste. Deleting a profile deletes its opinions.
- Only Pro and Ultra sync, like the rest of the library; the ranking itself stays on the device.

## Options considered

### Option A: one row per title, newest write wins (chosen)

- Pros: one table, one rule; a withdrawal needs no separate tombstone list.
- Cons: withdrawn rows stay on the server (a few bytes per title).

### Option B: Ma liste's model, rows plus `sync_tombstones`

- Pros: same shape as the existing sync.
- Cons: two places to read and reconcile for a three-state value.

## Consequences

### Positive

- A profile's taste follows it on every screen of the household.

### Negative

- Free households still keep opinions on one device.

### Neutral

- A remote opinion whose title the screen has never seen is skipped until a later push carries the title.

## References

- [ADR 0031](0031-local-recommendations-from-watch-history.md)
