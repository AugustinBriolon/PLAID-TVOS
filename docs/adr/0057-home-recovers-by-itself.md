# 57. The home recovers by itself and says why it failed

Date: 2026-11-25

## Status

Accepted.

## Context

- App Review rejected the first iPhone build because the home showed an error (2.1(a)). Commit 28da787 added two
  more attempts, TMDB's alternate host and a « Réessayer » button.
- The owner then saw the same error on the first launch after an install, with that fix in place; a relaunch
  cleared it. The other tabs, loaded seconds later, were fine. The cause could not be reproduced on a simulator and
  the build kept no trace of the error.

## Decision

- TMDB requests use a session that waits for connectivity (`waitsForConnectivity`, 15 s per request, 20 s in all)
  instead of failing the instant no network path is ready.
- A failed home tries again by itself after 5, 10, 20, then every 30 seconds, for as long as it is on screen.
  Nobody has to relaunch the app or find the button.
- Each failure is reported to the Worker as `home_failed` with a short anonymous reason: `url:<URLError code>`,
  `http:<status>`, `decoding`, `empty`. The admin lists the reasons for the period. A non-200 answer from TMDB now
  carries its status instead of a generic « bad server response ».

## Consequences

- The cause of the first-launch failure is still unknown; the next occurrence will name it in the admin.
- A device that is really offline shows the loading placeholders up to 20 seconds before the error.
- One more event type; it carries no title, no address, no identifier beyond the account when signed in.
