# Plaid

Native Apple TV (tvOS) media library written in SwiftUI with a Netflix-like 10-foot interface: browse its own TMDB catalog, keep a personal list, resume where you stopped and play the best stream from your own extensions in one click.

## Scope and responsibilities

**What the app does:**

- Browses its own TMDB catalog (movies and series): billboard, numbered Top 10, streaming platforms and studios, sagas with their release order and a fan viewing order for universes such as Marvel or Middle-earth (ADR 0044), awarded titles and genre rows on Apple TV, iPhone and iPad alike, one search for films, series, people and studios, shown as rows (films and series first) each with a paged « Voir tout » page (ADR 0072), that understands typos (« hunnger game » → Hunger Games) from an index of known names carried by the apps (ADR 0046, 0069, 0070), a search inside Ma liste and a release calendar explored day by day and turned month by month with a circle on the clickpad (ADR 0068, 0069), « Déjà vu » and a Letterboxd import (public diary feed, or the export zip with every film, rating, heart and the watchlist) that feed the suggestions (ADR 0045, 0047), full title pages with every season (ADR 0026).
- List pages (Accueil, Films, Séries, Ma liste, Recherche) cross-fade their full-screen background to the backdrop of the focused title.
- Shows title pages with directors and cast (each opens that person's filmography), seasons, episodes (with progress) and the titles TMDB recommends from this one; "Bande-annonce" opens the trailer in the YouTube app (ADR 0028).
- Queries every enabled extension in parallel, ranks the results (codec the device decodes, cinema recordings and 3D last, the profile's preferred audio language, instant, best quality the TV can display) and plays the best one directly. A manual source picker remains available: it reads each release name (`ReleaseInfo`) and shows resolution and HDR, origin (Remux, Blu-ray, web service), sound, languages, subtitles, size and warnings in plain words, with filters by resolution and French audio.
- Resumes a title on the source, the audio and the subtitles used last time by that profile, when they still exist (ADR 0041).
- Picks French audio and subtitles automatically from the file's embedded tracks (forced subtitles with French audio, full subtitles otherwise); both can be changed from the player.
- Draws text subtitles at a size suited to the screen; Réglages → Lecture & audio changes the size and adds a dark band, with a preview (ADR 0033). Image subtitles keep the file's look.
- Suggests titles in a "Pourrait vous plaire" row, ranked on the device from what the profile watched and from the titles it marked "J'aime" or "Je n'aime pas" (long press on a suggestion, or the two buttons on a title page); these opinions stay on the device (ADR 0031).
- Tracks watch progress: "Reprendre la lecture" row, resume position, episode watched at 90 %, "Épisode suivant · S2:É5" action in the player with a countdown the viewer sets in Réglages (off, 5 to 30 s), never offered for an episode not aired yet; « Recommencer » can be undone for 8 s with « Revenir à … », and on the Apple TV a button that acts hands the focus back so a second click never repeats it (ADR 0074); a per-film subtitle offset in the track panel (± 0.25 s steps); subtitles in Plaid's style or the system Accessibility caption style; Apple TV switches the TV to the film's frame rate when « Adapter au contenu » is on. « Masquer les spoilers » (Réglages → Métadonnées) blurs the picture and hides the synopsis of episodes not started. A profile can carry a four-digit code (profile editor), kept as a salted hash in this device's Keychain, not synced, asked again after 10 minutes away from Plaid. Ma liste opens with « Prochains épisodes »: the episodes coming in the next 30 days of every followed series. A thin glass calendar button at the right of its title opens the release calendar of the whole library, past and to come: every film (its release in the viewer's country) and every episode of every series in Ma liste or in progress (up to 120). On iPhone it scrolls through the weeks like Apple's Calendar, with arrows that always work and a glass « Aujourd'hui » button; on Apple TV it is a month grid with a day agenda. Dates come from TMDB, one request per series (all seasons at once) or film, kept on the device and asked again after 12 hours only for titles that can still change. On iPhone and iPad, the bell beside it opens a Notifications page: automatic reminders at 9:00 on the day a followed series' episode or a followed film comes out, planned on the device from the same dates, with a switch per title (ADR 0075), and « Événements Plaid », an opt-in for event notices the owner publishes from a list signed offline with `scripts/editorial/publish.mjs` (ADR 0076). The Apple TV source picker is a full-screen cover cut to the safe area (`SourcePickerLayout`), so a long title or a long list can no longer push it off the television.
- Keeps "Ma liste" and the watch progress locally, per **profile** (create, edit, delete, switch from the Profils destination; up to 6 profiles; extensions are shared, each profile can turn them on or off).
- Shows the active profile's "Reprendre la lecture" and "Ma liste" on the Apple TV home screen (Top Shelf extension; the app must be on the top row). Selecting an item opens its page, the Play button plays it.
- Lists the household's extensions, managed on the web account portal (`https://app.plaidtv.com`); the TV cannot add or remove them (ADR 0027). When an extension is added, the portal asks it for one sample title and warns if it returns no direct link.
- Follows Apple's Human Interface Guidelines for contrast (also with Increase Contrast), type sizes, Dynamic Type on iPhone and iPad, and VoiceOver labels, with a few recorded deviations (ADR 0034).

**What it does not do:**

- Launch offer: a free week on Pro and Ultra yearly, once per customer, on the App Store and the web (ADR 0039).
- Records views of the plans screen in the apps, sales (real or test), web checkouts started and devices signed out by a plan limit; the admin console shows the last 30 days (ADR 0038).
- « J'aime » / « Je n'aime pas » follow the profile on every screen with Pro and Ultra (ADR 0040).
- Offline downloads on iPhone and iPad only for streams from extensions on an allowlist kept by Plaid (admin console), today the Creative Commons demo: App Review forbids saving media from arbitrary third-party sources (ADR 0035, 0037).
- Picture in Picture on iPhone and iPad: leaving the app while a film plays, or « Image dans l’image » in the player, puts it in the system window at once; libVLC's pictures are drawn through an Apple display layer, so the film never changes player (ADR 0094).
- No peer-to-peer engine: sources without a direct link are listed but not playable; use an extension that returns direct links.
- No transcoding: playback uses libVLC (TVVLCKit), which plays MKV, DTS/TrueHD and embedded SRT/PGS subtitles, but 4K HEVC cannot be decoded in real time on an Apple TV HD; such sources are tried last. Direct play falls back to the next candidate (up to 3) on error or when no picture appears.

**Main dependencies:**

- **TMDB** (`api.themoviedb.org`, `image.tmdb.org`) — catalog, search, title pages, episodes, artwork, cast, watch providers.
- **metahub** (`images.metahub.space`) — artwork fallback for library entries saved with IMDb ids before ADR 0026.
- **User-configured extensions** (stream extension protocol, called "extensions" in the UI) — stream sources (`/stream/{type}/{id}.json`).

## Architecture

```text
Sources/            # Shared core: compiled whole by the Apple TV app AND the iPhone app (ADR 0086)
├── Design/         # Theme tokens + the few pure components both apps draw (artwork, avatars, badges)
├── Shared/         # Also compiled into the Top Shelf extension (AppGroup, TopShelf entries)
├── Assets.xcassets/ # Generated icon + Top Shelf images (scripts/generate-brand-assets.swift)
├── Resources/      # Awards data, search index
├── Models/         # stream extension protocol models, stream parsing, load state
├── Services/       # MediaService (network), ImagePipeline (decoded, cached artwork), LibraryStore, ExtensionStore (Keychain),
│                   # StreamRanker, PlaybackSourcePolicy, Sync/ (account, CloudSyncEngine), Billing/, AirPlayVideo/
└── Features/       # View models and playback (PlaybackCoordinator, PlayerController, VLCPlayerEngine), per screen
AppleTV/            # Apple TV app only (target Plaid)
├── App/            # Entry point, dependency wiring, image cache sizing
├── Design/         # Focus-driven components (cards, rows, buttons, states, remote ring)
└── Features/       # Views, same folder names as Sources/Features: Profiles, Root (icon rail), Home, Detail, Streams, Player…
Mobile/             # iPhone and iPad app only (target PlaidMobile): views, app entry point
└── Cast/           # Chromecast, AirPlay video, local media server, external display
TopShelf/           # Top Shelf extension (ADR 0015)
Config/             # Generated entitlements and Info.plists (from project.yml)
Tests/PlaidTests/  # Swift Testing unit tests
```

- Views render only; loading and rules live in `@Observable @MainActor` view models and services.
- `MediaProviding` abstracts the network so view models and the playback coordinator are tested with stubs.
- `PlaybackCoordinator` turns "Lecture" into a `PlaybackSession` (ranked candidates, resume point, next episode); `PlayerController` drives the libVLC engine (`VLCPlayerEngine`) with candidate fallback, "no picture" detection and default track selection (`TrackSelector`); `PlayerView` is the SwiftUI overlay.
- Player remote: click = play/pause (or confirm a seek), left/right = seek preview that accelerates (10 → 60 s per press), drawing a circle on the clickpad ring (about a quarter turn at the edge, a straight swipe never counts) = fast seek, down = Audio / Sous-titres buttons that open a track panel (both columns, click to choose, Menu to close), Menu = cancel the seek, else hide the controls, else close the player. Seeking pauses on a preview frame with its timestamp; frames come from a background grid generated during playback (`ThumbnailProvider`), since addons provide no trickplay images.
- Long press on a "Reprendre la lecture" card: remove it from the row (watched marks are kept) or toggle Ma liste. Focus returns to the card or button that started playback when the player closes.
- Design tokens and the visual language are described in [DESIGN.md](DESIGN.md). Decisions are recorded in [docs/adr](docs/adr).

## Getting Started

### Prerequisites

- macOS with Xcode 26 or later (tvOS 18+ SDK), `curl` and `shasum` (preinstalled)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- An Apple TV on tvOS 18+ paired with Xcode (Developer Mode enabled), or a tvOS simulator runtime (`xcodebuild -downloadPlatform tvOS`)
- An Apple developer team set in `project.yml` (`DEVELOPMENT_TEAM`)

### Fetch the playback engine and generate the project

TVVLCKit and MobileVLCKit (official VideoLAN builds of the same libVLC, ~120 MB and ~250 MB, checksum-verified, resumable) are downloaded into the git-ignored `Vendor/` folder:

```bash
./scripts/fetch-vlckit.sh
```

```bash
xcodegen generate
```

### Build, install and run on an Apple TV

```bash
xcrun devicectl list devices
```

```bash
xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "id=<APPLE_TV_UDID>" -derivedDataPath build -allowProvisioningUpdates build
```

```bash
xcrun devicectl device install app --device <APPLE_TV_UDID> build/Build/Products/Debug-appletvos/Plaid.app
```

```bash
xcrun devicectl device process launch --device <APPLE_TV_UDID> com.h6245.plaid
```

### Configure extensions

Pair the Apple TV with an account (Réglages → Compte): approve it from the iPhone app (Réglages → « Connecter une Apple TV », ADR 0098) or on the account portal. Then add extension manifest URLs on the account portal at `https://app.plaidtv.com`. The TV reads the list on every sync; each profile can turn an extension on or off in Réglages → Extensions. URLs are stored in the Keychain and only their host is ever displayed. Stream lookups skip an extension whose `manifest.json` declares no `stream` resource for the title's type or id prefix (read once per launch; an unreadable manifest means the extension is asked anyway), and the next episode prefers a source with the same `bingeGroup` as the one playing; resuming another episode of a series from its page starts with the release group, audio and subtitles of the last episode watched (ADR 0090). When the file has no subtitle in the viewer's language and the mode wants full subtitles, the player adds one from an extension that declares a `subtitles` resource (asked with `videoSize` and `filename`). A source's `proxyHeaders` (Referer, User-Agent) are sent by libVLC with the stream and with its seek previews.

### Backend and public domain

| Task | Command |
|---|---|
| Worker tests (needs the `openssl` CLI for the StoreKit certificate-chain tests) | `cd backend && npm test` |
| Create the database (once), then put its id in `backend/wrangler.toml` | `cd backend && npx wrangler d1 create plaid-db && npm run d1:init:prod` |
| Set the Worker secrets (once). `PASSWORD_PEPPER` (from `openssl rand -base64 32`) is mixed into every password hash (ADR 0051): keep a copy in a password manager, losing it invalidates every password | `cd backend && npx wrangler secret put JWT_SECRET && npx wrangler secret put ADMIN_PASSWORD && npx wrangler secret put PASSWORD_PEPPER` |
| Open web subscriptions (ADR 0030): in a Stripe sandbox, one product per plan with prices whose lookup keys are `plaid.pro.monthly`, `plaid.pro.yearly`, `plaid.ultra.monthly`, `plaid.ultra.yearly`, `plaid.ultra.lifetime`; customer portal on; webhook to `/api/billing/stripe/webhook` on API version `2026-08-26.dahlia` with events `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`, `customer.subscription.created`, `customer.subscription.updated`, `customer.subscription.deleted`, `invoice.paid`, `invoice.payment_failed`, `charge.refunded`, `charge.dispute.created`. `STRIPE_SECRET_KEY` is a restricted key (`rk_…`): Customers, Checkout Sessions, Subscriptions and Customer portal write, Prices read | `cd backend && npx wrangler secret put STRIPE_SECRET_KEY && npx wrangler secret put STRIPE_WEBHOOK_SECRET` |
| Open web subscriptions in live mode: activate the account, then run the script with a live secret key; it creates the same products, prices, portal and webhook as the sandbox, keeps what already exists, and stores the webhook secret and the key in the Worker without printing them. Invoices carry "TVA non applicable, art. 293 B du CGI" on their own: the Worker sets it on each new customer and on the lifetime purchase's invoice | `scripts/setup-stripe-live.sh` |
| Let Apple report renewals, expiries and refunds by itself (ADR 0030): in App Store Connect → the app → App Information → App Store Server Notifications, set the Production and Sandbox URLs to `https://plaid-tv.pages.dev/api/billing/apple/notifications`, version 2 | — |
| At public launch, stop TestFlight (`Sandbox`) purchases from unlocking plans. The App Review account `review@plaid-tv.app` keeps buying in Sandbox, so later versions pass review. Remove the variable to test purchases again | `cd backend && npx wrangler secret put APPLE_REJECT_SANDBOX` (value `1`) |
| Let named accounts keep buying in Sandbox after the launch switch, e.g. the owner testing a TestFlight build (comma-separated e-mails) | `cd backend && npx wrangler secret put APPLE_SANDBOX_EMAILS` |
| Be told about each sale (Apple or Stripe) in a chat: an incoming-webhook URL that accepts a JSON `text` or `content` field, for example a Telegram bot (`https://api.telegram.org/bot<token>/sendMessage?chat_id=<id>`), Discord or Slack. The message reads like a receipt: offer, price, channel, real or test mode, short account id and date, never an e-mail address; Telegram gets it formatted, other services as plain text. "Tester l'alerte de vente" in the admin sends a sample. Unset: no alert. For a Telegram channel, `scripts/setup-telegram-alerts.sh` asks for the bot token, finds the channel, sends a test message and stores the secret | `cd backend && npx wrangler secret put ALERT_WEBHOOK_URL` |
| Launch funnel (ADR 0056): the apps count the first open and first playback of an install and every failed playback at `POST /api/events/<step>`; « Parcours » in the admin shows the 30-day funnel | nothing to set |
| Bug reports, ideas and crash reports (ADR 0055): sent by the apps (Réglages) and the support page form to `POST /api/reports`, announced in the same chat as the sales, listed under « Signalements » in the admin. Needs migration `0009_reports.sql` | no secret: uses `ALERT_WEBHOOK_URL` when set |
| Turnstile on the support form (ADR 0058): create a widget in the Cloudflare dashboard (Turnstile → Add widget, hostnames `plaidtv.com` and `plaid-tv.pages.dev`, mode Managed), then store its two keys. Unset: the form works without the check | `cd backend && npx wrangler secret put TURNSTILE_SITE_KEY` then `npx wrangler secret put TURNSTILE_SECRET` |
| Public site pages (ADR 0087, 0088, 0089): `/extensions/`, `/guides/`, `/sagas/`, `/comparatif/…`, `/meilleures-apps-apple-tv/`, `/alternative-tv-time/`, `/nouveautes/`, `/presse/`, `/a-propos/`, plus `sitemap.xml`, `llms.txt`, `_routes.json` and `_headers`, are generated from `backend/src/pages/site-*.ts` into `site/public/` and committed (saga titles come from `backend/src/pages/saga-titles.json`: after editing `universes.json`, run `cd backend && node scripts/fetch-saga-titles.ts` first); `npm test` fails while they are stale or carry a banned term. After a deploy, tell Bing and other IndexNow engines what changed | `cd backend && node scripts/build-site.ts`, deploy with `cd site && ../backend/node_modules/.bin/wrangler pages deploy public --project-name plaid-tv`, then `scripts/indexnow-ping.sh` |
| Weekly App Store funnel (ADR 0093): impressions → product page views → first-time downloads, and first-time downloads per source and campaign, from the App Store Connect analytics reports (needs `asc` signed in; counts only, rows stay in a private temp folder) | `cd backend && node scripts/store-funnel.ts` |
| Bets check (ADR 0095, 0097): whether audit bets N1 (degraded home) and N2 (first play of anonymous iPhone installs) pass over the last 14 days, which ends the N4 freeze, and X2 (real sales, renewals); first customers are interviewed with `docs/audit/customer-interviews.md` (read-only production queries) | `cd backend && node scripts/bets-check.ts` |
| Retention cohorts (ADR 0096): the apps send `day-active` once per install and day; weekly cohorts by first open show D1, D7 and D30 among installs that played once (one read-only production query) | `cd backend && node scripts/retention.ts` |
| Samsung TV test app (ADR 0059): `samsung/`, packaged by `scripts/package-samsung.sh` into `samsung/dist/Plaid-Samsung.wgt` (unsigned) and `site/public/tv/` (served at `/tv/`). Its catalog goes through `GET /api/tmdb/*`, which needs the TMDB key | `cd backend && npx wrangler secret put TMDB_API_KEY`, then `cd site && npx --prefix ../backend wrangler pages deploy public --project-name plaid-tv` |
| « Lire sur… » (ADR 0060): the iPhone/iPad player hands the title, source, position and tracks to Plaid on an Apple TV of the account, which picks it up while open. Needs migration `0011_cast_requests.sql` | `cd backend && npx wrangler d1 execute plaid-db --remote --file=./migrations/0011_cast_requests.sql`, then `npx wrangler deploy` |
| « Lire sur… » outcome (ADR 0084): the Apple TV reports whether the handed-over title started or failed, and the iPhone keeps playing with the reason when it failed. Needs migration `0017_cast_outcome.sql` before the Worker | `cd backend && npx wrangler d1 execute plaid-db --remote --file=./migrations/0017_cast_outcome.sql`, then `npx wrangler deploy` |
| See which app build each device runs (ADR 0078): the admin overview groups app sessions of the last 30 days by version and by old host; the iPhone app suggests the App Store update at most once a day. Needs migration `0016_session_app_version.sql` before the Worker deploy | `cd backend && npx wrangler d1 execute plaid-db --remote --file=./migrations/0016_session_app_version.sql`, then `npx wrangler deploy` |
| Apply a database migration to production (back up first with `npx wrangler d1 export plaid-db --remote --output <file>`) | `cd backend && npx wrangler d1 execute plaid-db --remote --file=./migrations/<file>.sql` |
| Deploy the API Worker (first; no workers.dev host) | `cd backend && npx wrangler deploy` |
| Deploy the public domain proxy (`site/`, Pages project `plaid-tv`) | `cd site && ../backend/node_modules/.bin/wrangler pages deploy` |

## Tests

Unit tests (Swift Testing) cover stream parsing and ranking (including HEVC on Apple TV HD), default audio/subtitle selection on real track names, seek preview/acceleration and clickpad ring rotation math, the preview grid plan, the extension list mirror, Keychain storage, library/progress rules, episode navigation, playback resolution and view models.

```bash
xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "id=<APPLE_TV_UDID>" -allowProvisioningUpdates test
```

Use `-destination "platform=tvOS Simulator,name=Apple TV 4K (3rd generation)"` instead when a tvOS simulator runtime is installed.

Navigation is checked by a scripted-remote audit (`UITests/`, ADR 0032, 0068 and 0082), on an Apple TV or the tvOS simulator; `PlayerButtonsTests` replays the player's « Recommencer » and « Épisode suivant » on a local test series and prints a pass rate per check (ADR 0074), and `ResumeReturnTests` the way back from a resumed title on the local account of `scripts/resume-test-server.py` (ADR 0099); there are no functional UI tests (see [ADR 0002](docs/adr/0002-unit-testing-with-swift-testing.md)). Before a release, check on the device: icon rail navigation (move left from any card or press Menu on a page, Menu on the Search keyboard too; moving right closes the rail; Menu on a title page goes back; pressing Menu repeatedly goes back, opens the rail, moves it to Accueil, then leaves the app; a quick burst of Menu presses never leaves, ADR 0082), billboard and rows, Ma liste add/remove, direct play of an MKV source with picture and subtitles, audio/subtitle menus during playback, seek preview with arrows and with a circular gesture on the clickpad ring (cannot be automated), long-press removal from Reprendre la lecture, resume, "Épisode suivant" near the end of an episode, search, Réglages PIN flow.

## Development

| Task | Command |
|---|---|
| Regenerate the Xcode project after adding/removing files | `xcodegen generate` |
| Regenerate the icon and Top Shelf images (ADR 0013) | `swift scripts/generate-brand-assets.swift` |
| Update a saga's viewing order (ADR 0044): edit `scripts/saga-timelines/universes.json`, then regenerate; every title is checked against TMDB and anything not released yet is left out | `python3 -I scripts/saga-timelines/generate.py` |
| Probe the formats an extension returns and whether a 2023+ Samsung TV plays them (asks for the URL, hidden) | `scripts/probe-stream-formats.sh > stream-formats.tsv` |
| Build and run the iPhone/iPad app (`Mobile/`, shares the core with the Apple TV app; tab bar, home, films, series, Ma liste, search, title page, player, sign-in, settings, profiles, paywall; iPad uses a wider billboard and larger posters. In a debug build, `SIMCTL_CHILD_PLAID_DEMO_EXTENSION=https://plaid-tv.pages.dev/demo xcrun simctl launch booted com.h6245.plaid` starts it with the Creative Commons demo extension) | `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "platform=iOS Simulator,name=iPhone 17" -derivedDataPath build build` |
| Focus audit with a scripted remote on a real Apple TV (ADR 0032): install the app first, then run the routes; lines starting with `AUDIT\|` are the result (`TRAP` = a move refused although an element lies straight that way) | `xcodegen generate --spec UITests/project.yml --project UITests && xcodebuild -project UITests/PlaidUITests.xcodeproj -scheme PlaidFocusAudit -destination "id=<APPLE_TV_UDID>" -allowProvisioningUpdates test` |
| Debug playback tools (debug builds): `PLAID_VLC_LOG=console` (or a file path) prints libVLC's log; `PLAID_DEBUG_PAUSE_TEST=1` pauses 4 s then resumes, `=2` taps pause during buffering, marking the audio route and latency; `PLAID_DEBUG_BACKGROUND_VIDEO_GRACE=5` turns the video track off after 5 s in the background instead of 3 minutes, and each return to the app is timed (`PICTURE back after`); on iPhone `PLAID_DEBUG_PLAY_URL` plays a link at launch (`documents:name.mp4` for a file copied with `devicectl device copy to`) | `xcrun devicectl device process launch --device <UDID> --console --environment-variables '{"PLAID_VLC_LOG":"console","PLAID_DEBUG_PAUSE_TEST":"1","PLAID_DEBUG_PLAY_URL":"documents:tone.mp4"}' com.h6245.plaid` |
| Compile app and tests without a device | `xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "generic/platform=tvOS Simulator" build-for-testing` |

Contributors to the Samsung (`samsung/`) and LG webOS (`webos/`) TV apps: read the contributor rules in [.claude/CLAUDE.md](.claude/CLAUDE.md) and [ADR 0083](docs/adr/0083-tv-web-apps-delegated-to-contributors.md) first (folder ownership, no deploys, additive API changes, free-plan request budget).

Conventions (also in [.claude/CLAUDE.md](.claude/CLAUDE.md)):

- UI strings are French; code, comments and docs are English.
- Use `Theme` tokens, never hardcoded colors or sizes in features.
- New logic goes into a service or view model with a unit test; views stay pure.
- `project.yml` is the source of truth; do not edit `Plaid.xcodeproj` by hand.

## Security model

- `https://plaidtv.com/` is the product page (features, plans, FAQ, changelog, structured data); the account portal and admin answer on `app.plaidtv.com`, the API stays on `plaidtv.com`. See [ADR 0081](docs/adr/0081-product-page-on-apex-portal-on-app-subdomain.md).
- The Apple TV opens no local port: extensions are added on the authenticated account portal, and the server enforces the plan cap. See [ADR 0027](docs/adr/0027-web-managed-extensions-and-public-domain.md).
- Plans come from per-source entitlements (Apple, Stripe, admin); StoreKit transactions are accepted only with a valid Apple signature chain ending at the pinned Apple Root CA - G3, and one purchase unlocks one account; the Stripe webhook is accepted only with a valid `Stripe-Signature`, and no card data reaches Plaid. See [ADR 0030](docs/adr/0030-entitlements-and-stripe-web-checkout.md).
- Addon URLs (which embed instant API keys) are stored in the Keychain, migrated once from the pre-2.0 `UserDefaults` keys. See [ADR 0004](docs/adr/0004-local-persistence-userdefaults-and-keychain.md).

## Related documentation

- [DESIGN.md](DESIGN.md) — design system and tvOS interaction rules
- [docs/adr](docs/adr) — architecture decision records ([ADR 0007](docs/adr/0007-libvlc-playback-engine.md): why libVLC instead of AVPlayer)
- [docs/seo-geo-brief-2026-12-09.md](docs/seo-geo-brief-2026-12-09.md) — search and AI-answer visibility plan for plaidtv.com (builds on [docs/aeo-audit-2026-12-08.md](docs/aeo-audit-2026-12-08.md))
- stream extension protocol
