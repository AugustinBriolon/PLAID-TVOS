# 49. Scrub previews reuse the resolved link

Date: 2026-11-23

## Status

Accepted.

## Context

- The owner's extensions all started answering with an error video: "usage limit exceeded, check your debrid
  account". AllDebrid's site showed nothing.
- An extension's stream link (Torrentio and the like) is a resolve address: each time it is opened, the extension
  asks the debrid service to unlock the file, then redirects to the file.
- On Apple TV the scrub previews open the stream once per frame, up to 40 frames in the
  background per playback, plus one per scrub. Each opening was a new unlock: one film could cost the account
  dozens of unlocks instead of one.
- Whether those unlocks are what tripped the limit cannot be read from Plaid: the extension only relays the debrid
  service's refusal.

## Decision

- When playback starts, the previews follow the source link once (`LinkResolver`: one request for a single byte,
  redirect not followed) and use the address it redirects to for every frame.
- Until that address is known there is no preview. If it cannot be resolved, previews stay off for that playback
  rather than reopening the source link.
- The player itself still opens the source link once, as before.

## Options considered

### Option A: resolve once, previews on the final address (chosen)

- Pros: one extra request per playback instead of up to forty unlocks; previews unchanged.
- Cons: a final address that expires during a very long session stops the previews.

### Option B: drop scrub previews

- Pros: no extra request at all.
- Cons: loses a feature the Apple TV relies on for seeking.

## Consequences

### Positive

- A playback costs the debrid account one unlock (plus one resolve) whatever the scrubbing.

### Negative

- No preview for the first second of playback, while the address is read.

### Neutral

- iPhone has no scrub previews and is unchanged.

## References

- [ADR 0048](0048-episode-numbering-follows-the-add-ons.md)
