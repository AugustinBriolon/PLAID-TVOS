# 56. Launch funnel events

Date: 2026-11-25

## Status

Accepted. Extends ADR 0038.

## Context

- ADR 0038 counts accounts, plan-screen views and sales. Nothing says how many installs open the app, how many
  ever play something, or how often a playback fails, so a weak launch could not be located.

## Decision

- Three more events in the `events` table, sent by the apps to `POST /api/events/<step>` (the paywall route's
  generalisation; `/api/events/paywall` keeps working for shipped builds):
  - `first_open`: the first launch of an install;
  - `first_play`: the first time a video actually starts on an install;
  - `play_failed`: every playback no source could open.
- The first two are sent once per install (a flag in `UserDefaults`). Each carries the platform only, plus the
  account id when signed in. No title, no source, no device identifier.
- The admin shows the funnel for 30 days: first opens → new accounts → first plays → plan views → trials → sales,
  with the open-to-play rate and the failed playbacks.
- `PlaybackCoordinator` exposes two closures the apps wire to `AuthService`: tests send nothing.

## Consequences

- An install that existed before this build counts one `first_open` when it updates.
- A reinstall counts again: the figures are installs, not people.
- The App Store privacy answers must list « Usage data → Product interaction » (linked to the account when
  signed in, not used for tracking) before the build that sends them is submitted.
