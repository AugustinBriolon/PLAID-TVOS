# 67. Server guards that fit the free plan: attempt gates and clean-up on write

Date: 2026-11-27

## Status

Accepted.

## Context

The capability audit (`docs/capabilities.md`) found, on the server:

- no limit on password attempts or on account creation;
- a malformed JSON body crashed `login`, `register`, `device/confirm` and `sync/push` (uncaught exception, 500);
- a request header could turn an app session into a browser one, outside the plan's device limit;
- tables that only grew: there is no scheduled job, and delivered « Lire sur… » requests kept their payload, which
  can hold a link carrying a provider key.

The Worker runs on the free plan: 10 ms of CPU and a daily write budget (ADR 0051, 0063). A rate limiter backed by
the database would spend writes on every attempt.

## Decision

- `AttemptGate`: an in-memory counter per key, as the admin login already used. It guards pairing-code polls
  (ADR 0066), password attempts (8 per address and e-mail, 40 per address, 15 minutes) and account creation (10 per
  address an hour). Over the limit the answer is 429.
- Bodies are parsed with a fallback everywhere; a body that is not JSON answers 400.
- A session that was opened by an app stays an app session whatever later headers say.
- Clean-up rides on writes that already happen:
  - sending a « Lire sur… » request deletes requests older than an hour;
  - handing a request over empties its payload;
  - asking for a pairing code deletes codes dead for an hour (ADR 0066);
  - signing in deletes the account's sessions revoked more than 30 days ago.

## Consequences

- The gates live in one isolate's memory: they reset on a cold start and are not shared between isolates. They slow
  an attack; they do not stop a distributed one. A real limiter needs Workers Paid or a Durable Object.
- A client can still declare itself a browser at sign-in. Closing that needs attestation (ADR 0058, postponed).
- `events`, `reports` and `sync_tombstones` are still kept for good.
- A household behind one address shares the 40-attempt and 10-account ceilings.
