# 63. A request and write budget per open screen: the pulse

Date: 2026-11-27

## Status

Accepted. Builds on ADR 0051 and 0052 (Workers Free), 0053 (delta push) and 0060 (cast polling).

## Context

- The owner asked whether 10 or 100 households of 1 to 5 profiles can watch at once, at the lowest cost. Third
  parties scale by themselves: TMDB and the extensions are called from each household's own device and address.
  What is shared is the Worker and D1, on the free plan: 100 000 requests and 100 000 written rows a day.
- Measured on production (D1 insights, 2026-11-26, a handful of households): 2 404 authenticated requests, 5 882
  written rows; 77 % of the writes came from `refreshSessionIdentity`, which rewrote the session's name on every
  account, devices and sync request.
- Counted in the apps, a playing Apple TV made about 1 200 requests an hour: the cast poll every 5 s (720), the
  account reload every minute (2 requests, 120) and a progress push about every 10 s (360). The free plan's daily
  requests covered about 83 screen-hours: roughly 40 households of an evening.

## Decision

- The session's name is written only when it changed; `authenticate` already keeps last-seen within 5 minutes.
- `GET /api/pulse[?cast=1]`: the one request an open app repeats (Apple TV every 10 s, iPhone and iPad every minute).
  It returns a `stamp`, a hash of the plan and the extension lists, and with `cast=1` a pending « Lire sur… »
  request. The app reloads its account only when the stamp changes, or after 5 minutes without an answer.
- A receiving screen's « seen » time is written once a minute, not every 20 s; « open » is an ask in the last 90 s.
- While a title plays, the saved position is pushed once a minute instead of every 10 s; the end of playback and
  every edit still go out after 3 s.
- A server test fails if an open screen that changes nothing writes to the database again.

## Consequences

- A playing Apple TV makes about 420 requests an hour (360 pulses, 60 pushes): the free plan's requests cover about
  240 screen-hours a day, roughly 120 households of an evening, and its writes more than that. Past it, Workers
  Paid (5 $ a month) is the next step; nothing in the design changes.
- A « Lire sur… » request is picked up within 10 s instead of 5 s; an extension added on the portal reaches an open
  Apple TV within 10 s instead of a minute.
- Another screen resumes at most a minute behind while the first still plays; exact once it stops.
- Builds before this one keep the old rhythm until they are updated; `/api/cast/next` stays for them.
- Known, not done: sync queries filter on `lower(profile_id)` and read the account's whole history per pushed row
  (about 100 rows today). Harmless at this size; to revisit when histories grow.
