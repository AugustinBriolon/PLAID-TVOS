# 77. plaidtv.com is the public domain; plaid-tv.pages.dev keeps serving installed apps

Date: 2026-12-08

## Status

Accepted. Extends [ADR 0027](0027-web-managed-extensions-and-public-domain.md) (public domain on the Pages project).
Amended 2026-12-08: builds from iPhone 1.4 and Apple TV 1.5 call the API on `https://app.plaidtv.com`, so the apex can
become the product page (ADR 0081). The Worker answers the API on every host, so earlier builds on `plaidtv.com` and on
the old host keep working.

## Context

Everything public (portal, pairing page, admin, privacy and support pages, the API and the demo extension) was served
from `plaid-tv.pages.dev`, the Pages project that forwards every request to the `plaid-api` Worker. The owner bought
`plaidtv.com` and wants it to be the address people see and the apps call.

The old host cannot go away: the iPhone, Apple TV, TestFlight and Samsung builds already installed call
`https://plaid-tv.pages.dev/api/...` and do not update themselves. A 301 on the API would break them, because clients
do not replay a POST body after a redirect. The demo extension URL `https://plaid-tv.pages.dev/demo` is stored in the
database (download allowlist, every account's add-on list).

## Decision

- `plaidtv.com` (and `www.plaidtv.com`, redirected to the apex) is added as a custom domain of the `plaid-tv` Pages
  project. No new Worker, route or DNS logic: the same Worker answers on both hosts.
- New builds call `https://plaidtv.com` (`AuthService.defaultBaseURL`, TV web and Samsung `api.js`); legal pages,
  paywall text and store metadata name `plaidtv.com`.
- On the exact host `plaid-tv.pages.dev`, GET requests for pages read by people (`/`, `/pair`, `/admin`, `/privacy`,
  `/support`) answer 301 to the same path on `plaidtv.com`, query kept, so an old TV's pairing QR code still works.
  The API, `/demo` and `/tv` are never redirected. Preview hosts (`*.plaid-tv.pages.dev`) are left alone.
- The demo extension keeps its stored `plaid-tv.pages.dev/demo` URL: rewriting it would migrate user data for no gain.
- The Stripe webhook and the App Store Server Notifications URL stay on `plaid-tv.pages.dev`: moving the Stripe
  endpoint creates a new `whsec_` secret, and both keep working on the old host.
- The Tizen widget `id` stays `https://plaid-tv.pages.dev/tv`: it is the app's identity, not an address.

## Consequences

- Sign-in on the web portal is per origin: someone signed in on the old host signs in again on `plaidtv.com`.
- The support form's Turnstile widget must list both hostnames, or the form fails on the new domain.
- `plaid-tv.pages.dev` must stay live for as long as any installed build may call it; it costs nothing to keep.
- App Store Connect (privacy, support and marketing URLs) and the Stripe customer portal privacy link are changed by
  hand; `scripts/setup-stripe-live.sh` sets the portal links on its next run.
