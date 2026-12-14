# 93. The store funnel is read from App Store Connect analytics reports, one script, counts only

Date: 2026-12-14

## Status

Accepted. Completes ADR 0087 on campaign links: says how their results are read.

## Context

- The audit (`docs/audit/product-audit-2026-12-14.md`, bet N3) found no view of the store funnel: we know installs
  from our own `first_open` events, not how many people saw the app in the store, opened its page, or came from
  plaidtv.com.
- Every App Store link on plaidtv.com already carries `?ct=<page>` (ADR 0087, `appStoreLink` in
  `backend/src/pages/site-layout.ts`). App Store Connect only reports a campaign when the link also carries the
  team's provider token `pt`, which the public API does not return: it is copied once from App Store Connect
  (App Analytics → Acquisition → Campaigns → Generate campaign link).
- An ONGOING analytics report request exists since 2026-12-14 (`35a40b55-f7c3-48de-97a1-43cf5b8d28d9`). Apple
  publishes weekly instances a few days later; the first ones were not there yet on 2026-12-14.

## Decision

- `backend/scripts/store-funnel.ts` reads two weekly reports through `asc`: « App Store Discovery and Engagement
  Standard » (impressions, product page views) and « App Downloads Detailed » (first-time downloads by source type
  and campaign). It downloads every segment of every weekly instance into a private temporary folder, checks size
  and MD5 against Apple's inventory, and prints two Markdown tables: the weekly funnel with its two rates, and
  first-time downloads per week, source type and campaign.
- Only first-time downloads count; redownloads and updates are not new people.
- Columns are read by header name. A missing column stops the script and prints the header Apple sent, so a format
  change cannot silently produce zeros. The pure part (`store-funnel-report.ts`) is tested in
  `backend/test/store-funnel.test.ts`.
- Report rows never enter the repository: the script prints counts, and the weekly numbers that matter go into the
  audit by hand.
- `pt` goes into `appStoreLink` as soon as the owner gives it; the site is then rebuilt (`node scripts/build-site.ts`)
  and deployed by the owner.

## Consequences

- One command gives impressions → page views → downloads per week, the measure bet N3 asks for.
- Campaign rows stay at « - » until `pt` is live on the site, and only cover visits after that deploy.
- Apple applies privacy thresholds to small counts; at our volume some weeks may show no row for a campaign.
- The script depends on `asc` being signed in on the machine running it; nothing runs in the Worker or costs requests.
