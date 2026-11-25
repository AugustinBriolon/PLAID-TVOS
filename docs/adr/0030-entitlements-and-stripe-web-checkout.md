# 30. Entitlements per source and Stripe web checkout

Date: 2026-11-15

## Status

Accepted. Amends [ADR 0024](0024-plaid-tiers.md) (source of truth for the plan).

## Context

- `accounts.plan` was written by two sources: the StoreKit route and the admin console. Each could overwrite the
  other; an Apple refund report once cleared an admin grant.
- Households must be able to subscribe on the website (brief `docs/superpowers/specs/2026-11-15-multi-platform-design.md`),
  and future clients (Samsung TV, macOS DMG) cannot use StoreKit.

## Decision

- **One row per purchase source** in `entitlements(account_id, source, product_id, plan, expires_at_ms, …)`,
  `source` ∈ `apple | stripe | admin`. Migration `0003_entitlements.sql` copies existing plans and drops nothing.
- **`accounts.plan` is a cache** of the best active row (highest plan, then longest expiry), written by
  `recomputePlan` after every change. Apps, portal and admin keep reading the same columns. `accountPlan`
  recomputes when the cached row has just expired, so a lower active source takes over.
- **Admin "Free" withdraws the admin grant only**; a plan the household paid for stays.
- **Stripe without an SDK:** `fetch` to the Stripe REST API and a WebCrypto HMAC check of `Stripe-Signature`
  (5-minute tolerance). Routes: `POST /api/billing/stripe/checkout`, `/portal`, `/webhook`.
- **One catalogue:** Stripe prices carry lookup keys equal to the Apple product ids (`plaid.pro.monthly`, …).
  Prices live in Stripe; no price id is configured in the Worker.
- **Stripe API version pinned** (`Stripe-Version: 2026-08-26.dahlia` on every call); the webhook endpoint uses the
  same version. Checkout sessions carry `integration_identifier` and never `payment_method_types`; subscriptions
  use the `flexible` billing mode. Prices are tax-inclusive (`tax_behavior: inclusive`) so a later Stripe Tax
  activation keeps the displayed price. The customer portal cancels at period end and schedules downgrades for
  the end of the period.
- **One Stripe Customer per account**, created before the first checkout and stored in
  `accounts.stripe_customer_id` (migration `0004_stripe_customer.sql`). Events resolve the account through it;
  `metadata.account_id` is only a fallback, as Stripe recommends.
- **Webhook events:**
  - `checkout.session.completed` and `checkout.session.async_payment_succeeded`: lifetime purchase, granted only
    when `payment_status` is not `unpaid` (delayed methods such as SEPA). `async_payment_failed` grants nothing.
  - `customer.subscription.created|updated|deleted`: the plan follows the subscription price's lookup key, so a
    plan change in the customer portal is picked up.
  - `invoice.paid`, `invoice.payment_failed`: the Worker re-reads the subscription and stores its period end.
  - `charge.refunded` (full refund) and `charge.dispute.created`: withdraw the lifetime purchase, matched by
    its PaymentIntent.
  - Each write carries the event time; an older event never overwrites a newer row. An event about another
    subscription than the live one is ignored. A failed Stripe call answers `500` so Stripe retries.
- **Restricted API key** (`rk_…`) with only: Customers write, Checkout Sessions write, Prices read, Subscriptions
  write, Customer portal write. A Stripe sandbox, not the shared test mode, for development.
- **One web subscription at a time:** checkout returns `409` while a Stripe entitlement is active; changes go
  through the Stripe customer portal.
- **Account deletion cancels the Stripe subscription first** and refuses to delete (`502`) if Stripe cannot be
  reached, so nobody keeps paying for a deleted account.
- **StoreKit transactions are verified** (`src/apple-jws.ts`, replacing the unverified decode of ADR 0024):
  the `x5c` chain must end at Apple Root CA - G3, pinned by SHA-256; each certificate is signed by the next and
  carries Apple's App Store marker OIDs (`1.2.840.113635.100.6.2.1` intermediate, `.11.1` leaf); the ES256
  signature is checked with the leaf key; the certificates must have been valid at the signed date; the bundle id
  must be `com.h6245.plaid`; the environment must be `Production` or `Sandbox` (TestFlight and App Review; local
  Xcode testing is signed by a local CA and never accepted). With `APPLE_REJECT_SANDBOX=1` (public launch) only
  `Production` is accepted, except for the App Review account `review@plaid-tv.app` and the e-mails listed in
  `APPLE_SANDBOX_EMAILS` (amended 2026-11-25): every later version is reviewed with Sandbox purchases, and refusing
  them would get it rejected. Sandbox server notifications are then acknowledged and ignored. WebCrypto and a small DER reader: no SDK, no network.
  A rejection answers `400` and logs its reason (`wrangler tail`).
- **One Apple purchase unlocks one account.** A signed transaction is not secret, so the entitlement stores Apple's
  `originalTransactionId` (unique index, migration `0005_apple_original_transaction.sql`); posting it from another
  account answers `409 purchase_claimed`. The owner can post it again (restore purchases).
- **Apple reports changes by itself** (App Store Server Notifications V2, `POST /api/billing/apple/notifications`,
  added 2026-11-17). The envelope and the transaction inside it go through the same verification; no API key is
  needed to receive them. The transaction is applied to the account that already claimed its
  `originalTransactionId`, with the same writer as the app's route (`src/apple-billing.ts`); a purchase no app has
  posted yet is acknowledged and ignored.
- The Apple TV app does not mention web purchase (App Review guideline 3.1.1(a) outside the US storefront).

## Consequences

### Positive

- A new store (Samsung, Stripe, Mac) is one more `source` and one writer; readers do not change.
- Admin grants, Apple and Stripe purchases coexist without overwriting each other.

### Negative

- Two Worker secrets (`STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`) and Stripe dashboard setup (prices with lookup
  keys, customer portal, webhook endpoint) before checkout opens. Without the key the portal hides the buttons.
- A refund of a subscription payment does not end the subscription by itself; cancel it in Stripe (the
  `customer.subscription.deleted` event then withdraws the plan).
- VAT: prices are consumer prices in the EU. Stripe Tax (`automatic_tax`) stays off until a tax registration is
  declared in Stripe; without one, Stripe collects nothing and reports no error.
- Refunds and renewals reach the Worker only once the notification URL is set in App Store Connect; until then a
  refund is seen when the app reports the revoked transaction again.
