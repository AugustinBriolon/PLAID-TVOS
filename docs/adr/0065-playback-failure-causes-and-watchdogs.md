# 65. Playback failures name their cause, and the player stops waiting for good

Date: 2026-11-27

## Status

Accepted.

## Context

Replaying failures with a fault-injecting test extension (see `docs/capabilities.md`) showed:

- A provider refusing a link (the « Unexpected provider response » of ADR 0062), an extension answering 500 and a
  missing network all read « Aucune source lisible sur cet appareil »: a device limit, which none of them is.
- A link answering 403, a file cut before its end and a frozen stream left « Chargement de la vidéo… » on screen for
  good. libVLC reports none of them as an error.
- A file cut by its source was taken for a finished episode: saved as seen, next episode started.
- `play_failed` carried no cause, and « no source found » did not send it at all.

## Decision

- `MediaProviding.lookUpStreams` returns the streams and, per failing extension, its host and why (`offline`,
  `timeout`, `http`, `invalid`). `fetchStreams` keeps its shape for the other callers. Only the host is kept: the
  rest of an extension address can carry a provider key.
- `PlaybackFailure` (pure, shared by both apps) picks the cause and its message:
  no extension · no network · extensions not answering (hosts named) · the provider's own message · link refused
  (status) · link expired (404/410) · nothing found · nothing directly playable · file unreadable · source
  interrupted. A provider message or a refused link adds the shared-account hint: one extension per profile.
- When the player gives up, one byte of the last link is requested (`LinkProbe`) to tell a refusal from an expired
  link, a dead network or a file this player cannot read. The player closes first; the alert follows.
- `PlaybackWatchdog` (pure, fed once a second by `PlayerController`):
  - still opening after 8 s: the link is asked directly, and an error or no network moves to the next source;
  - still opening after 30 s: next source;
  - same second for 3 s while playing: the loader shows; for 30 s: next source at the same position;
  - a file that ends with more than 30 s left was cut: not finished, next source at the same position.
  - a streamed file shorter than 2 min, or than 30 % of the title's TMDB runtime, is a debrid service's « not
    ready » clip (added 2026-12-07): never saved, never « vu », next source from the saved position. When it was the
    last source, the alert says the debrid service does not have the file yet (`not_ready`).
  Casting is left alone: the receiver keeps its own clock.
- `play_failed` carries `PlaybackFailure.code` and is also sent when nothing was found. The admin overview lists
  playback failures by cause, as it does for the home.

## Consequences

- A source that needs more than 30 s to open is dropped. With three candidates the wait is bounded at 90 s.
- The probe is one more request to the link's host, only after a failure.
- A provider's placeholder clip is caught by its length only. A placeholder as long as the title is not; a real
  file under 2 min (a short, a trailer added as a title) cannot be played from an extension. Downloads are exempt.
- Without a credits chapter, a file counts as seen from its middle at the earliest, so a short file is never seen
  from its first second.
- « Lecture impossible » offers « Réessayer »: the same title and episode with a fresh lookup.
- Builds published before this change keep the old messages; their `play_failed` counts under « ? ».
