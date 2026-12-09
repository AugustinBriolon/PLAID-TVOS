# 87. Static marketing pages on Pages, generated from one module

Date: 2026-12-09

## Status

Accepted. Phase 1 of [docs/seo-geo-brief-2026-12-09.md](../seo-geo-brief-2026-12-09.md). Extends
[ADR 0081](0081-product-page-on-apex-portal-on-app-subdomain.md) (product page at `plaidtv.com/`). Narrows
[ADR 0026](0026-own-tmdb-catalog-and-extension-vocabulary.md) for the website only (the word "add-on", below).

## Context

- The SEO/GEO brief asks for many narrow pages (extensions, guides, TV Time, press, about, changelog), each answering
  one question, because search and AI answers cite pages that match the sub-questions of a query.
- The product page is rendered by the `plaid-api` Worker. Workers Free gives 10 ms CPU and 100,000 requests a day for
  every household together (ADR 0051, 0052, 0063): marketing traffic must not spend that budget.
- Pages serves files under `site/public/` without running the Worker when `_routes.json` excludes their paths.
- The owner decided on 2026-12-09: the entity line says "avec extensions" (brief D1); comparison pages may name
  trackers with no link to piracy (D4); pages are not signed with a person's name (D5).

## Decision

- **Static files.** `backend/src/pages/site-pages.ts` holds each page (title, description, answer-first lead, body,
  FAQ, date) and renders the HTML, `sitemap.xml`, `llms.txt`, `_routes.json`, `_headers`, the logo and the IndexNow key
  file. `node backend/scripts/build-site.ts` writes them into `site/public/`; the output is committed and deployed with
  Pages as before.
- **One shell.** `backend/src/pages/site-layout.ts` holds the tokens, navigation, footer, entity line, "hosts no
  video" sentence and `Organization` JSON-LD, shared by the Worker's product page and the static pages.
- **Routing.** `_routes.json` is generated: each page's top folder is excluded from the Worker (`/x` and `/x/*`), next
  to the existing static paths. `/api`, `/demo`, `/pair`, `/admin`, `/privacy` and `/support` stay on the Worker.
- **Guards** (`backend/test/site.test.ts`): files on disk equal the generator's output; no competitor name, former
  name or piracy wording on any public page, using the names of `scripts/check-user-facing-terms.sh`; title ≤ 60 and
  description ≤ 155 characters, one `h1`, canonical, visible date, JSON-LD with `Organization` and `BreadcrumbList`,
  no link to an unknown page; every extension page says Plaid TV hosts no video.
- **"add-on" on the website.** ADR 0026 keeps the word out of the apps. On the website it appears exactly once, in the
  definition sentence of `/extensions/` ("Une extension de lecture, qu'on appelle aussi add-on…"), so the page answers
  people who search with that word. The product page keeps the existing ban; the test counts it.
- **IndexNow.** A public key file at the site root; `scripts/indexnow-ping.sh` sends the sitemap URLs after a deploy
  (Bing feeds ChatGPT search and Copilot).
- **App Store links** carry `?ct=<page>`. Campaign reports need the provider token `pt` from App Store Connect, not
  known in the repo yet: `appStoreLink` in `site-layout.ts` says where to add it.

## Consequences

- A copy change is an edit of `site-pages.ts`, then `node scripts/build-site.ts`, then a Pages deploy; forgetting the
  build fails `npm test`.
- New pages cost no Worker CPU or request; they are cached 5 minutes at the edge (`_headers`).
- Every claim on these pages must stay true in the shipped apps (App Review 2.3.1 reads the marketing URL): the facts
  were taken from `README.md`, the portal (`web-portal.ts`), the iPhone settings and `shared.ts` on 2026-12-09.
- The 404 for an unknown path is still the Worker's; a static 404 page was left out.
- Out of the code: Bing Webmaster Tools, a Wikidata item, the App Store description with the new entity line (needs a
  new app version), the YouTube demo and the press outreach are the owner's (brief §8).
