# 81. plaidtv.com is the product page; the account portal moves to app.plaidtv.com

Date: 2026-12-08

## Status

Accepted. Amends [ADR 0077](0077-plaidtv-com-public-domain.md) (which pages answer on which host).

## Context

`plaidtv.com/` served the account portal: a sign-in form filled in by JavaScript. Nothing on the domain said what Plaid
is, so search engines and answer engines (ChatGPT, Perplexity, Google AI features) had no page to quote, and could
confuse Plaid with the fintech of the same name. The AI-visibility audit (`docs/aeo-audit-2026-12-08.md`) ranks a
server-rendered product page at the apex as the first fix.

## Decision

- `GET plaidtv.com/` renders the product page (`backend/src/pages/landing.ts`): answer-first lead, features, plans,
  FAQ, dated changelog, meta description, Open Graph, canonical and `SoftwareApplication` JSON-LD. Cached 5 minutes.
- The account portal (`/`, `/pair`) and the admin console (`/admin`) answer on `app.plaidtv.com`, a **Workers custom
  domain** of `plaid-api` (Cloudflare creates its DNS record and certificate). It was first added to the `plaid-tv`
  Pages project, but a Pages custom domain needs a CNAME written by hand and the wrangler OAuth token cannot write DNS.
  Same Worker either way; Pages static files (`/tv`, `robots.txt`, `sitemap.xml`, `llms.txt`) are not served there.
- On `plaidtv.com`, `GET /pair` and `GET /admin` answer 301 to the same path on `app.plaidtv.com`, query kept. On the
  old host, `/`, `/pair` and `/admin` go to `app.plaidtv.com`; `/privacy` and `/support` to `plaidtv.com`.
- Links into the portal are built by `portalOrigin(url)`: the pairing QR code (`verifyUrl`) and Stripe success, cancel
  and customer-portal return URLs point at `app.plaidtv.com` when the request came through `plaidtv.com`, `www` or the
  old host, and keep the request's own origin on previews and in tests.
- The Worker answers the API on every host. Installed builds keep calling `plaidtv.com` or the old host, never
  redirected (a redirect would drop POST bodies, ADR 0077); new builds call `https://app.plaidtv.com/api/...`.
  `/demo`, `/tv`, `/privacy` and `/support` stay on `plaidtv.com`.
- The product page sends `#apercu`, `#profils`, `#appareils`, `#extensions`, `#compte` and `?billing=` to the portal
  host in the browser: a fragment never reaches the Worker, and Stripe's customer-portal default return URL still names
  `plaidtv.com/#compte` until `scripts/setup-stripe-live.sh` runs again.
- `robots.txt` gains `Disallow: /pair` and a `Sitemap:` line; `sitemap.xml` and `llms.txt` are static files of the
  Pages project. Portal and admin pages already carry `noindex`.

## Consequences

- `app.plaidtv.com` must answer **before** this Worker is deployed; otherwise pairing links and Stripe returns point
  at a host that does not. The domain was attached on 2026-12-08 through the API
  (`PUT /accounts/{id}/workers/domains`).
- Sign-in on the web portal is per origin: people signed in on `plaidtv.com` sign in once more on `app.plaidtv.com`.
  No stored data moves.
- Every feature claim on the product page must stay true in the shipped apps (App Review 2.3.1 reads the marketing
  URL); prices are not written on the page, which points to the App Store instead.
