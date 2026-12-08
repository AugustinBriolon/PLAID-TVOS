# 84. « Lire sur… »: the screen reports whether playback started

Date: 2026-12-08

## Status

Accepted. Amends [ADR 0060](0060-cast-to-plaid-on-apple-tv.md). Closes item 1 of `docs/capabilities.md` § 7.

## Context

- The phone closed its player as soon as the Apple TV picked the request up (`/api/cast/status` = `playing`). Picking
  up is not playing: the TV can still fail (expired link, no source it can read, a series without episodes). The
  viewer was then left with nothing playing on either screen and no reason given.
- `/api/*` is a contract with shipped apps (ADR 0083): `status` must keep its meaning for phones already installed.

## Decision

- **Server.** `cast_requests` gains `outcome` (`started` | `failed`) and `outcome_message` (migration 0017).
  `POST /api/cast/result { id, outcome, message? }` is accepted once, only from the screen that took the request,
  only after it took it. `GET /api/cast/status` keeps `status` and adds `outcome` and `message`.
- **Apple TV.** A handed-over request now carries the server's `id`. `PlaybackCoordinator` reports `started` when a
  source really starts (`rememberSource`) and `failed` with the message the viewer sees (`fail`). Leaving the player
  before it started reports nothing.
- **iPhone.** After the pick-up the phone keeps its player paused and waits for the outcome (`CastFollowUp`): started
  → close; failed → resume here and show « La TV n'a pas pu lire : … »; nothing within 45 s (an older TV build, or a
  viewer who left) → close, as before.

## Options considered

### Option A — the TV reports through the server (chosen)
- Pros: works whatever the network between phone and TV; reuses the request row and the phone's existing poll.
- Cons: one more column pair, one route.

### Option B — the phone waits a fixed delay before closing
- Pros: no server change.
- Cons: still blind to failures; only delays the same dead end.

## Consequences

### Positive
- A failed hand-over no longer loses the film: it resumes on the phone, with the reason.

### Negative
- The phone's player stays open (paused) up to 45 s longer after the pick-up.

### Neutral
- Budget (ADR 0051, 0063): per hand-over, one more request and one written row from the TV, and up to 45 more status
  polls from the phone. Hand-overs are rare; nothing repeats per screen-hour.
- Order: migration 0017, then the Worker, then Apple TV 1.6; a phone with this build falls back to the old behaviour
  until then.

## References
- `backend/src/cast.ts`, `Sources/Services/Cast.swift`, `Mobile/MobileCastSheet.swift`
