# 38. Launch measurements and the lifetime price

Date: 2026-11-23

## Status

Accepted. Completes [ADR 0036](0036-plans-limit-profiles-not-devices.md).

## Context

- ADR 0036 changed the plans without usage data (three accounts) and listed what to measure: conversion, the Pro
  share of sales, and how often a limit blocks someone.
- Nothing recorded a sale's time or mode (real or test), a web checkout started, or a device signed out by a limit.
- The 99 € lifetime purchase paid for itself in 20 months against Ultra yearly (60 €).

## Decision

- An `events` table (migration 0007) records `sale` (product, source, `test` for TestFlight, Xcode and Stripe test
  purchases), `checkout_started` (web) and `limit_kick` (session kind). Recording never throws.
- The admin console shows the last 30 days: new accounts, real sales, conversion (paying accounts over new accounts),
  Pro share of real sales, web checkouts started, devices signed out by a limit; test sales are counted apart.
- Lifetime Ultra becomes 149 € on the web and 149,99 € on the App Store (France as base territory, other
  storefronts by equalization). `scripts/setup-stripe-live.sh` replaces a live price whose amount changed: the new
  price takes the lookup key over and the old one is archived, so current subscribers keep theirs.

## Options considered

### Option A: a small event log in D1 (chosen)

- Pros: the three figures the plans depend on, in the admin, with no third-party tracker.
- Cons: paywall views in the apps are not recorded yet (they need a new build).

### Option B: App Store Connect and Stripe reports only

- Pros: no code.
- Cons: no limit blocks, no single view across Apple and the web, delayed reports.

### Option C: an analytics SDK

- Pros: funnels out of the box.
- Cons: sends viewing behaviour to a third party, a new privacy label, more than the three figures needed.

## Consequences

### Positive

- Whether the plans of ADR 0036 work can be read in the admin from the first sales.

### Negative

- Sales before this change are not in the log; conversion is a launch proxy, not a cohort.

### Neutral

- Lifetime buyers pay 149 € from now on; earlier buyers keep their purchase. (Since 2026-12-09: 149,99 € on the web
  too, the App Store price.)

## References

- [ADR 0036](0036-plans-limit-profiles-not-devices.md)
