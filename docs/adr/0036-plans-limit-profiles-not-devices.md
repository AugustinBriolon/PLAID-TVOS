# 36. Plans limit profiles, not devices

Date: 2026-11-23

## Status

Accepted. Supersedes the device limits of [ADR 0030](0030-entitlements-and-stripe-web-checkout.md).

## Context

- Plans counted Apple TVs (Free 1, Pro 2, Ultra 4) and browsers (1, 1, 2). The iPhone and iPad app opens the same
  kind of session as the Apple TV, so on Free signing in on an iPhone signed the Apple TV out.
- The browser only reaches the account website: nothing plays there.
- Video comes from the household's own extensions, so another device costs Plaid nothing. Profiles are what keep a
  plan to one household.
- With the iPhone launch many people will meet Plaid on a phone, without an Apple TV. There is no usage data yet:
  three accounts.

## Decision

| | Free | Pro | Ultra |
|---|---|---|---|
| Profiles | 1 | 3 | 6 |
| Apple devices (TV, iPhone, iPad) | 1, any kind | 3 | No limit |
| Account website | No limit | No limit | No limit |
| Cloud sync | — | ✓ | ✓ |

- "No limit" is `null` in the plan limits; the Worker still applies a silent ceiling of 50 sessions per kind
  (`DEVICE_FAIR_USE_CAP`) against an account resold to many households.
- The server, the account website and the admin follow at once: every plan only gains devices. The apps' own texts
  ("2 Apple TV · 1 navigateur") and the App Store subscription descriptions change with the next builds.

## Options considered

### Option A: profiles bound the household, devices are generous (chosen)

- Pros: matches the cost; the first device is free whatever it is; Ultra reads as the generous top tier.
- Cons: sharing within six profiles is allowed by design.

### Option B: Free on an Apple TV only

- Pros: pushes iPhone users to pay.
- Cons: someone without an Apple TV cannot try the iPhone app for free, on the week it launches.

### Option C: keep the per-TV counts

- Pros: no work.
- Cons: the iPhone signs the TV out on Free; limits nobody pays for.

## Consequences

### Positive

- Signing in on an iPhone no longer signs the Apple TV out on Pro or Ultra; the website never counts.

### Negative

- Until the next builds ship, the apps show lower limits than the server allows.
- The 99 € lifetime purchase pays for itself in 20 months against Ultra yearly (60 €): worth reviewing.
  (Reviewed: 149,99 € on the App Store since 2026-11-23, 149 € on the web portal.)

### Neutral

- To measure: Free to paid conversion at 7 and 30 days, the Pro share of sales, refunds in the first 3 days, and how
  often a limit blocks someone.

## References

- [ADR 0030](0030-entitlements-and-stripe-web-checkout.md)
