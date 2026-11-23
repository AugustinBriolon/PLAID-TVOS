# 39. Launch offer: a free week on yearly plans

Date: 2026-11-23

## Status

Accepted.

## Context

- The owner wanted a launch offer: a first month discounted or free, or a free week, on Pro.
- Free is permanent, so a trial only matters if it lets people feel what they pay for (sync, devices, profiles).
- Apple grants one introductory offer per customer and subscription group, ever. App Review (guideline 3.1.2) wants
  the trial and the price after it shown on the paywall.

## Decision

- Seven free days on **Pro yearly and Ultra yearly** only; monthly plans and the lifetime purchase are unchanged.
- App Store: a `FREE_TRIAL` / `ONE_WEEK` introductory offer on both yearly subscriptions, in every territory. It is
  created with the iPhone 1.1 / Apple TV 1.2 submission, whose paywalls show « 7 jours gratuits, puis … » when the
  customer is eligible (`EntitlementStore.freeTrialPrefix`); the builds in review do not.
- Web: the first Stripe purchase of an account gets `trial_period_days = 7` on a yearly plan (any earlier web purchase
  uses it up); the account website shows the same wording.
- Measurement: a sale event carries `trial`; the admin counts free weeks apart and real sales without them; the paid
  sale is counted when the same product renews after the trial; a trial cancelled before its end is not a sale.

## Options considered

### Option A: free week on yearly plans (chosen)

- Pros: whoever accepts commits to a year; the trial reassures instead of renting a month.
- Cons: no low-cost way in for monthly buyers.

### Option B: first month free on Pro monthly

- Pros: lowest barrier.
- Cons: most leave at the end of the free month; it uses up the customer's only introductory offer.

### Option C: first month at 0,99 €

- Pros: a card is committed.
- Cons: costs margin without a yearly commitment.

## Consequences

### Positive

- One offer, the same on the App Store and the web, measured in the admin.

### Negative

- Trial-to-paid conversion per cohort is read in App Store Connect and Stripe, not in the admin.

### Neutral

- An Apple customer who already had an introductory offer on these subscriptions is not shown the trial.

## References

- [ADR 0036](0036-plans-limit-profiles-not-devices.md), [ADR 0038](0038-launch-measurements.md)
