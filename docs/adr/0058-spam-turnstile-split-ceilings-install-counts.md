# 58. Spam: Turnstile on the web form, ceilings by origin, installs counted once

Date: 2026-11-25

## Status

Accepted. Extends ADR 0055 and 0056.

## Context

- ADR 0055 left three holes: someone changing IP addresses could send up to the daily ceiling of fake reports;
  anyone could inflate the funnel up to the hourly ceiling; and once the daily ceiling was hit, genuine users were
  refused too, with nobody told.
- The owner pays for nothing new (ADR 0051), and the Worker must stay under 10 ms of CPU.

## Decision

- The support form shows Cloudflare Turnstile when `TURNSTILE_SITE_KEY` and `TURNSTILE_SECRET` are set. The
  Worker checks the token with Cloudflare (one subrequest; waiting costs no CPU) and refuses a web report without
  a confirmed token. Without the secrets the form works as before.
- The daily ceiling of 300 now counts only anonymous reports without a Turnstile check (signed-out apps, or a
  client pretending to be one). Signed-in senders and checked visitors are held only to 5 per hour each.
- When a ceiling is hit (anonymous reports for 24 h, app events for 1 h) the owner gets one chat alert per window,
  recorded as a `cap_reached` event.
- The apps send a random install id (UUID kept in `UserDefaults`, not tied to the device or the person) with every
  event. First opens and first plays count distinct installs; events from older builds count one each.

## Consequences

- Faking reports from the web now needs to beat Turnstile; faking them as an app still works up to 300 a day, and
  signed-in spam is traceable to an account the admin can delete.
- Inflating the funnel now needs a fresh UUID per fake install: still possible, but each one is visible as such.
- App Attest (proof that a request comes from the genuine app) would close the app side; its server check is too
  heavy for the 10 ms budget, so it waits until the apps are actually abused.
