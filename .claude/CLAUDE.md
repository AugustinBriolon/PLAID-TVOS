# Plaid — project instructions

Movie and series apps for a household (own TMDB catalog, optional stream extensions), one account across screens.
The Apple apps are the reference; the TV web apps follow them.

## Repository map — who works where

| Folder | What | Owner | Stack |
|---|---|---|---|
| `Sources/` (shared), `AppleTV/`, `Mobile/`, `TopShelf/`, `Tests/`, `UITests/`, `project.yml` | Apple TV + iPhone/iPad apps (folders mirror targets, ADR 0086) | Owner | SwiftUI, libVLC |
| `backend/` | API Worker `plaid-api` + D1 database `plaid-db`, account portal and admin pages | Owner (shared by every client) | TypeScript, Cloudflare Workers Free |
| `site/` | Pages project `plaid-tv`: proxies to the Worker, serves `site/public/tv/` (the TV web app copy) | Owner | Cloudflare Pages |
| `samsung/` | Samsung TV app (Tizen web app, ADR 0059) | Tizen contributor | HTML/JS, no build step |
| `titanos/` | Titan OS TV app (Philips, JVC, Sharp), hosted web app (ADR 0085). Do not write into `site/public/tv/` | Owner | HTML/JS, no build step |
| `webos/` (to create) | LG TV app (webOS web app, ADR 0083). Do not write into `site/public/tv/` (Samsung's copy) | webOS contributor | HTML/JS |
| `docs/adr/` | Every decision and why. Read the ADRs a change touches before changing it | Everyone | |
| `docs/capabilities.md` | Current limits, one row per real situation | Everyone | |
| `docs/superpowers/specs/2026-11-15-multi-platform-design.md` | Multi-platform brief: API contract risks, phase gates | Everyone | |

## Rules for contributors (TV web apps)

Read ADR 0083 first. In short:

- Work on a branch and open a pull request. Only the owner pushes to `main`. Stay inside your folder; any change in
  `backend/`, `site/`, `scripts/` or the Apple folders is its own PR, reviewed by the owner.
- **You cannot deploy, migrate or read secrets.** There is one production (`plaidtv.com`, `app.plaidtv.com`,
  `plaid-tv.pages.dev`) and no staging. Never run `wrangler deploy`, `wrangler pages deploy`, `wrangler secret`,
  or `wrangler d1 execute --remote`. Test against a local Worker: `backend/.dev.vars` (git-ignored) with
  `JWT_SECRET=dev`, `PASSWORD_PEPPER=dev` and your own free `TMDB_API_KEY`, then
  `cd backend && npm install && npm run d1:init && npm run dev`. Tests need Node 23 or later. Or use production read-only
  with a test account the owner gives you.
- **The API is a contract with apps that cannot be force-updated.** Never rename, remove or change the shape of an
  `/api/*` route or field; add new ones. Never redirect `/api`, `/demo` or `/tv` on any host (shipped apps POST
  there). `backend/test/worker.test.ts` pins the routes the TV apps use; it must stay green (`cd backend && npm test`).
- **Free-plan budget.** The Worker runs on Workers Free: 10 ms CPU per request (error 1102 beyond), 100,000
  requests and 100,000 written D1 rows per day for all households together (ADR 0051, 0052, 0063). Before adding a
  repeating request (`setInterval`, polling, refresh on focus), count it per screen-hour and write the number in the
  PR. No heavy crypto in the Worker; batch D1 writes with `env.DB.batch`.
- **Pairing.** New clients ask `POST /api/device/code` with `{"secure": true}` and poll with the returned
  `pollSecret` as `secret` (ADR 0066). The current Samsung code still uses the older code-only flow: do not copy it.
- **Secrets.** The TMDB key never ships in a page: TMDB goes through `GET /api/tmdb/<path>`, which allows only listed
  paths (`backend/src/tmdb-proxy.ts`). A new path is a backend PR. Extension URLs embed private keys: never log them,
  show only their host.
- UI strings are **French**; code, comments, docs, commits and ADRs are **English**. A new decision gets an ADR
  (next free number in `docs/adr/`).

## Feature freeze (bet N4, ADR 0095)

Until bets N1 and N2 of `docs/audit/product-audit-2026-12-14.md` pass, the Apple apps get no new screen and no new
feature: only bug fixes, measurement, and the work of bets N1–N3. `cd backend && node scripts/bets-check.ts` says
whether they pass (read-only query on production). When a request adds a screen or a feature, say that it breaks the
freeze and wait for the owner's explicit go; once done, add it to the exceptions list under N4 in the audit.

## Apple apps

Native tvOS (Apple TV) app written in SwiftUI. Target: tvOS 18+, Swift 5 language mode, Xcode 27.

## Layout

- `project.yml` — XcodeGen spec (source of truth). Run `xcodegen generate` after adding/removing files; never hand-edit `Plaid.xcodeproj`.
- Folders mirror targets (ADR 0086): `Sources/` is compiled whole by BOTH apps; `AppleTV/` only by the Apple TV app; `Mobile/` only by the iPhone app. Put a file where its targets are; never add per-file include lists to `project.yml`.
- `AppleTV/App` — Apple TV entry point and dependency wiring. `AppleTV/Design/Components`, `AppleTV/Features/<Feature>` — tvOS-only components and views.
- `Sources/Design` — design tokens (`Theme.swift`) and the pure components both apps draw.
- `Sources/Assets.xcassets` — generated by `swift scripts/generate-brand-assets.swift` (ADR 0013); edit the script, not the PNGs.
- `Sources/Shared` + `Sources/Models` — compiled into both the app and the `TopShelf/` extension: keep them Foundation-only.
- `Sources/Models` — Codable models for the stream extension protocol and local library.
- `Sources/Services` — networking (`MediaService`), persistence (`LibraryStore`, `ExtensionStore`), pure logic (`StreamRanker`). Extensions are read-only on the TV, managed on the web portal (ADR 0027).
- `Sources/Features/<Feature>` — the screen's view model (and playback core); its Apple TV view is in `AppleTV/Features/<Feature>`, its iPhone view in `Mobile/`.
- `Mobile/Cast` — Chromecast, AirPlay video, local media server, external display.
- `Tests/PlaidTests` — unit tests (Swift Testing).
- `docs/adr` — Architecture Decision Records.

## Conventions

- UI strings are **French**; code, comments, docs and ADRs are **English**.
- Views are pure: data loading and business rules live in view models (`@Observable @MainActor`) or services.
- Dependencies are injected through the SwiftUI environment from `PlaidApp`; services sit behind protocols so tests can stub them.
- Use `Theme` tokens for colors, spacing, typography — no hardcoded values in features. Control scale goes through `Theme.Motion.scale(focused:pressed:)` so a click is visible on the focused element.
- Playback goes through libVLC (`VLCPlayerEngine`); AVPlayer cannot open the MKV/DTS/PGS files addons return. Diagnose playback issues from raw data (engine state, `ffprobe` on the stream URL), not from addon labels.
- Navigation is a custom icon rail (ADR 0010): the system sidebar cannot drop its backgrounds. The rail is gated (`railReady`/`railSuppressed` in RootView): enabled from the start it steals the initial focus while a page loads (ADR 0011).
- Profiles (ADR 0014): the library is per profile, stored in the App Group defaults. Migrations must COPY, never move or delete. Never install a build without the `application-groups` entitlement over the real app: its data then goes to an app-local file and the real store looks empty. This happened through a UI-test project that had an app target with the same bundle id and kept a stale copy in its build products (ADR 0016): a UI-test project must only contain the test bundle and launch the app by bundle identifier.
- Secrets (addon URLs embed instant keys) go to the Keychain, never to `UserDefaults` or logs.

## Commands

```bash
./scripts/fetch-vlckit.sh   # once per clone: TVVLCKit into Vendor/ (git-ignored), see ADR 0007
xcodegen generate
xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "generic/platform=tvOS Simulator" build-for-testing
xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "id=<APPLE_TV_UDID>" -allowProvisioningUpdates test
```

Unit tests run on the tvOS 27.2 simulator « Apple TV 4K (Plaid tests) », unsigned, without touching a real device:

```bash
xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "platform=tvOS Simulator,name=Apple TV 4K (Plaid tests)" CODE_SIGNING_ALLOWED=NO test
```

The physical Apple TV is still needed for playback, focus and UI-test checks.

<!-- BEGIN:app-review-gate -->
## App Review gate (before every upload)

Before any build leaves this machine for Apple — TestFlight internal or external, App Store, a review resubmission —
check the changes since the last uploaded build against the App Review Guidelines, and say the result in chat first.

1. **Scope.** Find the last uploaded build (`asc builds list --app <APP_ID> --limit 1`) and list what changed since
   (`git log --since=<its upload date>`): features, permissions, background modes, network calls, data sent off the
   device, purchases, metadata.
2. **Read the current guidelines**, not memory: https://developer.apple.com/app-store/review/guidelines/ (they change).
3. **Check each change**, at least:
   - 2.1 completeness: no crash, placeholder or dead end; the review demo account still signs in and reaches the change.
   - 2.3 / 2.3.1 accurate metadata, no hidden features: anything a reviewer cannot see (debug screens, diagnostics,
     automatic uploads, server switches) is either visible and named, or written in the review notes.
   - 2.5.1 public APIs only; 2.5.2 no code downloaded and run; 2.5.4 each background mode used only for its purpose.
   - 3.1.1 digital goods through in-app purchase, no outside payment link or call to action.
   - 5.1.1 data collection: every new kind of data sent off the device is declared in App Privacy (the privacy JSON
     below, then published in App Store Connect before an App Store submission), named in the privacy policy, and
     every new permission has a purpose string saying what it is for. 5.1.2: no tracking without App Tracking
     Transparency.
   - 4.2 minimum functionality and 5.2 intellectual property when screens or content are added.
4. **Verdict per change: pass, risk or blocker**, with the guideline number. A blocker stops the upload; a risk is
   fixed or written in the review notes. Uploading anyway, or publishing App Privacy, needs the owner's explicit go.

**Here:** App ID `6834354595` (iPhone/iPad and Apple TV). Privacy JSON: `docs/release/app-privacy.json`. Review notes and page: `docs/release/`. Upload: `scripts/release-testflight.sh`.
<!-- END:app-review-gate -->
