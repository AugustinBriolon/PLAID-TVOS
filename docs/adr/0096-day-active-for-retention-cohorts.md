# 96. One `day_active` event per install and day, to read retention

Date: 2026-12-14

## Status

Accepted. Adds an app event to ADR 0038 / 0056; puts bet X1 of `docs/audit/product-audit-2026-12-14.md` into
practice. Allowed by the N4 freeze (ADR 0095): it is measurement.

## Context

- Bet X1 asks whether Plaid becomes a weekly habit: D7 ≥ 25 % of installs that played once. The apps only send
  one-time steps (`first-open`, `first-play`) and failures, so a return visit leaves no trace and retention cannot be
  computed.
- Budget (ADR 0051, 0063): Workers Free allows 100,000 requests and 100,000 written rows a day for everyone.

## Decision

- Both apps send `POST /api/events/day-active` at most once per local calendar day and install: at launch and on
  each return to the foreground (`AuthService.reportDaily`, day kept in `UserDefaults` under
  `plaid.event.day-active.day`). It carries what every app event carries: platform and the random install id.
- The Worker stores it as `day_active` through the existing route, under the existing hourly ceiling of 3,000 app
  events.
- `backend/scripts/retention.ts` reads production (one read-only D1 query, last 90 days) and prints weekly cohorts by
  first open: installs, installs that played once, and among those D1, D7 and D30, the share with a `day_active` on
  day 1, 7 and 30 after the first open (24 h steps). A day not over yet, and installs opened before the first
  `day_active` ever received (older builds), are left out rather than counted as gone. The pure part is tested in
  `backend/test/retention.test.ts`.

## Consequences

- Cost: one request and about two written rows (row and index) per active install and day; 1,000 active installs a
  day use about 1 % of the requests and 2 % of the writes.
- Privacy: App Privacy already declares Product Interaction for analytics, linked to the user
  (`docs/release/app-privacy.json`); nothing new to declare.
- Readable only after the Worker is deployed and the next builds ship; the first D7 a week later, D30 a month later.
- Days count from the first open in 24 h steps, not calendar days: an install opened at 23:00 and back at 09:00 the
  next morning counts on day 0, not day 1. Strict, so D1 reads low rather than high.
- A reinstall draws a new install id and starts a new cohort entry.
