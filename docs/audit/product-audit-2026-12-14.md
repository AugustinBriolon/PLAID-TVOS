# Product audit and roadmap — 2026-12-14

Built from raw production data, not from ADRs or summaries. Every number below comes from `plaid-db` (D1, read-only
queries run 2026-12-14), App Store Connect (`asc`) and the repository history. Re-run the queries in the appendix to
check or refresh them.

## 1. What the raw data says

### Who uses Plaid (2026-11-23 → 2026-12-14, three weeks after launch)

| Measure | Value | Source |
|---|---|---|
| Accounts | **6** (4 Ultra, 2 free) | `accounts` |
| Real sales | **0** — the 4 `sale` events are all `test: true` (sandbox) | `events.name='sale'` |
| App Store reviews | **0** | `asc reviews list --app 6834354595` |
| Installs (distinct `installId` with `first_open`) | iPhone 55, Apple TV 13 | `events` |
| New installs per week (iPhone + TV) | 26 → 29 → 16 (falling) | `events` |
| Screens seen in the last 7 days | 16 TV/phone sessions, 7 portal sessions | `sessions.last_seen_at_ms` |
| User-written ideas or bugs (not tests) | **1**: « Avoir les extensions CRUD sur l'app » | `reports` |
| Cast/AirPlay reports | 42, nearly all from the owner's « Plaid Sim » devices | `reports.kind='cast'` |
| Commits in the last 30 days | 453 (of 459 total); 90 ADRs | `git log` |

Two accounts hold 92 of the 111 sessions: most activity is the owner's household, App Review and testers.

### Activation funnel, by install

| Segment | Installs | Reached a home with degraded catalog (`home_failed fb:*`) | Saw paywall | **First play** |
|---|---|---|---|---|
| iPhone, never signed in | 31 | 10 (32 %) | 0 | **3 (10 %)** |
| iPhone, signed in | 24 | 8 | 17 | 4 (17 %) |
| Apple TV, never signed in | 5 | 1 | 1 | 4 |
| Apple TV, signed in | 8 | 6 | 1 | 8 |

Reading:

- **A stranger on iPhone almost never plays anything** (3 of 31). The Apple TV numbers look healthy only because
  they are mostly the owner's devices.
- **One install in three gets a degraded home** (catalog requests fail, TMDB trending fills in). Top code:
  `fb:url:-1` (20 installs, unknown URL error), then `fb:empty:r1:i20` (11), `fb:missing:f13` (4). A first
  impression of the product is broken a third of the time.
- **`play_failed` is spread thin** (no_ext, not_ready, format, cut, expired…): no single playback bug dominates.
  `no_ext` (3 iPhone installs) is the structural one: nothing to play without an extension, and an extension can
  only be added on the web portal (ADR 0027). The only real user idea asks exactly for that.
- **The store funnel is blind**: no App Store Analytics report request exists, so impressions → page views →
  downloads are unknown. The 55 iPhone installs cannot be attributed to search, the site or word of mouth.

### Diagnosis

Plaid is a deep, polished player (saga orders, Letterboxd import, calendar, cast, profiles, 90 decisions recorded)
with **no proven value loop for someone who is not the owner**. Engineering output is high (≈15 commits a day);
product outcome is not measured beyond first open / first play, and what is measured says the first five minutes fail.
The memory note « ~120 households » is a capacity budget, not a user count: today the user count is in single digits.

Three structural risks sit under every roadmap item:

1. **Value depends on a third-party extension the user must find and paste on a website.** It is the activation
   wall, and the App Review exposure (third-party streams, guideline 5.2) the team already designs around.
2. **Catalog depends on TMDB** under a commercial licence still being requested (`docs/release/tmdb-commercial-request.md`).
3. **Revenue has never been tested with real money.** Price, plan split and trial (ADR 0039) are untested assumptions.

## 2. Roadmap as falsifiable bets

Each bet has a metric read from the raw data, a threshold decided now, and a date. Missing the threshold kills or
reshapes the bet; it does not move the date.

### Now (until 2027-01-11) — make the first five minutes work for a stranger

| # | Bet | Work | Pass if | Read from |
|---|---|---|---|---|
| N1 | Degraded home is a fixable bug, not the network | Log the underlying error domain/code behind `url:-1`; reproduce on a fresh install on cellular and on a corporate-like proxy; fix | `home_failed` installs ≤ 5 % of new installs for 2 weeks | `events` query A2 |
| N2 | A stranger reaches a first play without the web portal | iPhone already adds extensions (ADR 0027 amendment, 2026-11-29). Done 2026-12-14 (ADR 0092): the « no extension » title page offers « Créer un compte » / « Ajouter une extension » (TV: pairing or QR to the portal) and reports `no_ext:detail` once per install. Plaid still provides no source: the threshold likely needs the own-media bet | First play ≥ 40 % of anonymous iPhone installs within 24 h; read `no_ext:detail` installs as the denominator | query A1 |
| N3 | We can see where users come from | App Store Analytics ongoing request created 2026-12-14 (`35a40b55-f7c3-48de-97a1-43cf5b8d28d9`); weekly funnel by `cd backend && node scripts/store-funnel.ts` (ADR 0093, no data yet on 2026-12-14); site links carry `ct=`, campaigns count once the provider token `pt` is added and the site redeployed | Impressions → page view → download known per week | ASC analytics |
| N4 | Feature freeze on depth | No new screen or feature until N1 and N2 pass; bug fixes and measurement only (ADR 0095, rule in `.claude/CLAUDE.md`). Exceptions, on the owner's go: picture in picture on iPhone/iPad, 2026-12-14 (ADR 0094); approving an Apple TV sign-in from the iPhone app, 2026-12-14 (ADR 0098); subtitles on a Chromecast, 2026-12-14 (ADR 0060); the mini player while casting and playing on the iPhone, 2026-12-18 (ADR 0060) | `cd backend && node scripts/bets-check.ts` says N1 and N2 pass; on 2026-12-14: N1 13/45 degraded (29 %), N2 0/19 played | `bets-check` |

### Next (Jan → Feb 2027) — prove someone keeps it and pays

| # | Bet | Work | Pass if |
|---|---|---|---|
| X1 | Plaid becomes a weekly habit | `day_active` (one event per install and local day) added 2026-12-14 (ADR 0096); cohorts by `cd backend && node scripts/retention.ts`; readable once the Worker is deployed and the next builds ship | D7 ≥ 25 % of installs that played once |
| X2 | Someone pays real money | First 10 real customers; talk to each one (`customer-interviews.md`, after each sale alert). Sales and renewals read by `cd backend && node scripts/bets-check.ts` (ADR 0097); on 2026-12-14: 0 real sales. Owner runs one real purchase end to end, then refunds | ≥ 10 real sales (non-test) by 2027-02-28; ≥ 1 paid month renewed |
| X3 | We know the job Plaid is hired for | 8 interviews with households that played at least once (TestFlight external + site visitors): what did you use before, what made you open Plaid tonight | A one-sentence job statement that 6 of 8 recognise |

### Later (spring 2027) — the ambitious bet, gated on X1 and X3

**Become the best 10-foot player for the media a household already owns.** Add legitimate own-media sources
(Jellyfin / Plex / SMB / WebDAV / a NAS on the local network) next to extensions. Plaid's strengths — libVLC direct
play of MKV/DTS/PGS, frame-rate matching, French audio/subtitle choice, profiles, Top Shelf, cast — are exactly what
own-library users lack on Apple TV, and the source is not a grey area for App Review. Extensions stay; they stop being
the only door. This also widens the platform story already started (Samsung, Titan OS, webOS).

Gate: start only if X3's job statement is about « watching my films well on the TV » rather than « finding something to
stream ». If it is the latter, the ambitious bet is instead recommendation/curation (Rewind, Letterboxd-weighted
suggestions) and this section is rewritten.

Kill criterion for the whole product direction: if by 2027-03-31 D7 is below 10 % and there are fewer than 10 paying
households, stop adding features and decide keep-as-personal-tool vs. repositioning.

## 3. What would show this audit is right — outside the owner and Claude

- **Production numbers moving against the thresholds above**, re-read with the appendix queries, not described.
- **Strangers using the product on camera**: 5 unmoderated first-run sessions (friends of friends, not the household),
  recording from install to first play. Count where they stop.
- **Real money**: non-test `sale` events and Apple/Stripe payouts.
- **Public signal**: App Store ratings and written reviews (zero today), TestFlight external feedback.
- **The interviews of X3**: the job statement is right only if users recognise it unprompted.

## Appendix — queries

Run from `backend/` with `npx wrangler d1 execute plaid-db --remote --json --command "<sql>"` (read-only).

A1 — funnel by install, platform and sign-in:

```sql
WITH e AS (SELECT name, json_extract(detail,'$.platform') p, json_extract(detail,'$.installId') i, account_id a
           FROM events WHERE detail LIKE '%installId%'),
     o AS (SELECT DISTINCT p, i FROM e WHERE name='first_open')
SELECT o.p, EXISTS(SELECT 1 FROM e WHERE e.i=o.i AND a IS NOT NULL) signed, count(*) n,
       sum(EXISTS(SELECT 1 FROM e WHERE e.i=o.i AND name='first_play')) played,
       sum(EXISTS(SELECT 1 FROM e WHERE e.i=o.i AND name='home_failed')) degraded,
       sum(EXISTS(SELECT 1 FROM e WHERE e.i=o.i AND name='paywall_view')) paywall
FROM o GROUP BY 1, 2;
```

A2 — home and playback failures by code (distinct installs):

```sql
SELECT name, json_extract(detail,'$.platform') p, json_extract(detail,'$.code') c,
       count(DISTINCT json_extract(detail,'$.installId')) installs
FROM events WHERE name IN ('home_failed','play_failed') GROUP BY 1, 2, 3 ORDER BY installs DESC;
```

A3 — real revenue:

```sql
SELECT date(at_ms/1000,'unixepoch') d, detail FROM events
WHERE name='sale' AND json_extract(detail,'$.test') IS NOT 1;
```

Limits: installs include the owner's, testers' and App Review's devices (no flag separates them); `first_open` only
exists in builds since 2026-11-25; anonymous installs cannot be followed across reinstalls.
