# 97. Real sales and renewals are read from production, and each first customer is interviewed

Date: 2026-12-14

## Status

Accepted. Puts bet X2 of `docs/audit/product-audit-2026-12-14.md` into practice. Allowed by the N4 freeze
(ADR 0095): it is measurement and a process, no app change.

## Context

- On 2026-12-14 the four App Store subscriptions (Pro and Ultra, monthly and yearly) are approved and Stripe web
  checkout exists (ADR 0030), yet the 4 `sale` events in production are all tests: no real money yet.
- X2 passes with ≥ 10 real sales by 2027-02-28 and ≥ 1 paid period renewed. A `sale` event is recorded for a new
  product or for a free week turning paid (`setEntitlement`), not for a renewal: a renewal only moves the
  entitlement's `expires_at_ms`. No figure said whether anyone renewed.

## Decision

- `backend/scripts/bets-check.ts` also reads X2 (one more read-only query): every real `sale` (not `test`, not
  `trial`) joined with the entitlement it opened. A sale counts as renewed when that entitlement, same product, now
  runs more than a week past the first paid period (31 days monthly, 366 yearly). X2 never decides the N4 freeze,
  only N1 and N2 do. Tested in `backend/test/bets-check.test.ts`.
- No new event and no schema change: the entitlement already holds what a renewal changes.
- `docs/audit/customer-interviews.md` holds the message, five questions about what happened, and a log keyed by the
  account's short id (no name or e-mail, the file is committed). The owner writes to each of the first ten customers
  after the sale alert.

## Consequences

- One command shows sales and renewals next to the funnel bets they depend on.
- A customer who changes product (Pro to Ultra) has a new `sale` and the first one no longer finds its entitlement:
  it counts as a sale, not as renewed. Strict, so the renewal figure reads low rather than high.
- Refunds are not subtracted (Apple sends them as notifications that end the entitlement); at 10 sales they are read
  by hand from the alerts.
- The end-to-end real-money path (live App Store build, real card) has never been run; the owner runs it once and
  asks for a refund.
