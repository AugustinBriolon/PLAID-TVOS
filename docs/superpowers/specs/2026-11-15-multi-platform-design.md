# Plaid on every screen — design brief

Date: 2026-11-15 · Status: draft, not approved · Replaces the one-line goal
"ship Plaid on iPhone, iPad, macOS (DMG), tvOS and Samsung, and extract the backend".

## 1. The real goal

One Plaid account follows a household across its screens: same profiles, same "Ma liste", resume on any
screen where the last one stopped, same extensions. A platform is worth shipping only if it plays the
household's streams at least as reliably as the Apple TV does today.

"Every platform" is not the goal. Each platform is a bet with its own cost, store risk and playback risk,
and is opened only when its gate (section 6) passes.

## 2. What the current system already decides for us

Read from the code on 2026-11-15, not from memory:

| Area | Today | Why it matters for more clients |
|---|---|---|
| Backend | One Cloudflare Worker (`backend/src/index.ts`, ~1,200 lines) + D1, served through the `plaid-tv` Pages origin | Already a separate deployable. "Extracting" it is not the problem; its **contract** is. |
| API contract | Unversioned `/api/*`, no schema, no minimum client version | Four more clients will pin to it. A TV app cannot be force-updated. |
| Sync | Full pull of every row (no cursor); last-writer-wins on **client-supplied** `updatedAtMs` | A Samsung TV or a Mac with a wrong clock silently wins or loses every conflict. Payload grows with history. |
| Sessions | `X-Client-Kind` is `tv` or `browser`; plan caps count those two pools | A phone, an iPad and a Mac have no pool. |
| Billing | `accounts.plan` single column; StoreKit JWS is **decoded, not signature-checked** (`decodeAppleTransactionJWS`) | Anyone can forge an Ultra plan today. A DMG cannot use StoreKit; Samsung cannot use StoreKit. |
| Playback | libVLC (TVVLCKit) because extensions return MKV, DTS/TrueHD, PGS subtitles | The playback engine, not the UI, decides what each platform can play. |
| UI | SwiftUI, focus-driven 10-foot views; logic in `@Observable` view models and services | View models and services port to iOS/macOS; the views do not port to touch or pointer. |

## 3. Risks ranked by what kills the project, not by effort

1. **Store review.** An app whose main job is playing streams from user-installed third-party extensions is
   the category App Review (guideline 5.2.3) and Samsung Seller Office certification reject most often.
   One rejection on iOS can trigger a review of the tvOS app. This is the first thing to settle, before code.
2. **Playback coverage.** What fraction of the streams the household's extensions actually return can each
   device decode? Samsung TVs dropped DTS after 2018 models; Tizen's AVPlay is the only practical player.
3. **Billing integrity.** Unverified JWS today; three purchase channels tomorrow (Apple, web/Stripe for the
   DMG, Samsung or web for the TV).
4. **Sync correctness across clocks and clients.**
5. Code-sharing effort. Real, but the cheapest risk to recover from.

## 4. Platform decisions

| Platform | Codebase | Player | Distribution | Purchase | Verdict |
|---|---|---|---|---|---|
| tvOS | Existing | TVVLCKit | App Store | StoreKit 2 | Reference platform |
| iPadOS / iOS | Same Xcode project, new targets; shared core package; new touch views | MobileVLCKit | App Store | StoreKit 2 (same products) | Cheapest next step, highest review risk |
| macOS | Same core package; new pointer views (or Mac Catalyst from the iPad target) | VLCKit | DMG, Developer ID, notarized, Sparkle updates | Web checkout (Stripe); StoreKit unavailable outside the Mac App Store | Lowest review risk (no review) |
| Samsung (Tizen) | Separate web app (HTML/TS) — the web portal stack is the closest existing code | AVPlay | Samsung Seller Office (certification) | Samsung Checkout or web | Most expensive; open only after the playback gate |
| Android TV / Google TV | Not requested | ExoPlayer/libVLC | Play Store or sideload APK | Play Billing or web | **Challenge:** cheaper sideload path than Samsung for an extension-based app; decide with data, not habit |

## 5. Backend: what "extract" should mean

Not a rewrite and not a new host. Keep the Worker + D1. Do, in this order:

1. **Verify Apple transactions** with Apple's signed JWS chain (or App Store Server API) before any new client
   ships. Remove the `shortcut:` comment.
2. **Write the contract down.** OpenAPI spec for every `/api/*` route (`/ftn-apidoc`), served under `/api/v1`,
   with the current paths kept as aliases for shipped tvOS builds.
3. **Minimum client version.** Every client sends `X-Client-Kind` + `X-Client-Version`; the Worker answers
   `426 upgrade_required` below a floor per kind.
4. **Client kinds.** `tv | phone | tablet | desktop | browser`; plan caps defined per pool in one table.
5. **Entitlements, not a plan column.** `entitlements(account_id, source, product_id, expires_at_ms,
   original_transaction_id)`; `accounts.plan` becomes a value derived from the active rows. Migration copies
   today's plans; nothing is dropped.
6. **Sync v2.** Server-assigned change sequence; `GET /api/v1/sync/pull?since=<seq>`; conflicts resolved by the
   server's receive time for the same entity, client time kept only as a tie-breaker hint.
7. Split `index.ts` by route group only when 1–6 make it necessary. Moving files is not a goal.

## 6. Sequenced phases, each with a gate a third party can check

| Phase | Work | Gate (who or what says it is right) |
|---|---|---|
| 0. Evidence | Export the codec/container/audio/subtitle mix of real stream responses from the household's extensions; count `sessions.device_model`; read App Review 5.2.3 and Samsung content policy | A table checked into `docs/`, built from data, not estimates |
| 1. Backend hardening + web subscription | Section 5, steps 1–5; Stripe Checkout on the portal, Stripe webhook writes `entitlements` | Worker tests pass; a forged JWS is rejected; an old tvOS build still syncs against `/api/v1` aliases; a Stripe test-mode purchase on the portal unlocks Pro on the Apple TV |
| 2. Shared core | ~~Swift package~~ The `PlaidMobile` target compiles `Models/`, `Services/`, `Shared/` and the view models as they are (source membership in `project.yml`, like the Top Shelf extension): no `public` rewrite, no import change | Existing tvOS test suite passes unchanged; tvOS app runs. **2026-11-17: the core builds for iOS with one platform guard; tvOS app and tests compile. Tests not re-run: no Apple TV or tvOS simulator was reachable** |
| 3. iPad + iPhone | Touch views over the shared view models | TestFlight build accepted by App Review (external group) — the review decision is the gate  **Started 2026-11-17: home and title page (`Mobile/`), seen in the iPhone simulator. Tab bar, search, Ma liste and the player (MobileVLCKit, shared `PlayerController`) followed: a Creative Commons MKV plays and seeks in the simulator. The account sheet followed (sign-in checked against a local Worker: plan and extensions arrive). Profiles, paywall and an iPad-aware home (wider billboard, larger posters) followed the same day; player controls auto-hide after 5 s and dismiss on a tap beside them (same idle rule as Apple TV). Open: an iPhone session is opened as kind `tv`, so it takes one of the plan's screens and, on Free, signs the Apple TV out — owner's call. Still to check on a real device: session survival after force-quit** |
| 4. macOS DMG | Pointer views, VLCKit, Developer ID, notarytool, Sparkle, Stripe checkout writing to `entitlements` | `spctl --assess` passes on a clean Mac; a Stripe test purchase unlocks Pro on the Apple TV |
| 5. Samsung | Only if phase 0 shows ≥ an agreed share of streams playable with AVPlay | Real playback on Samsung Remote Test Lab devices (two model years); Seller Office certification |
| 6. Sync v2 | Section 5, step 6 | Contract tests run from every client against staging; a skewed-clock test case keeps the newer progress |

## 7. Out of scope until a gate asks for it

Rewriting the backend on another platform; cross-platform UI frameworks; LG webOS; shared UI between tvOS
and Tizen; offline downloads.

## 8. Owner decisions (2026-11-15)

- **Order:** Samsung next. iPhone, iPad, macOS and Android TV wait.
- **Web subscription:** subscribing on the website with Stripe (or similar) must work. It lands in phase 1
  (entitlements + Stripe Checkout + webhook), before Samsung, so the Samsung app can unlock plans bought on
  the web without its own store billing.
- **StoreKit JWS:** current unverified decoding is accepted while the app is unannounced and purchases are
  tests only. Signature verification stays in phase 1 and must ship before any public announcement.

Still open: web price vs StoreKit price; whether Samsung certification accepts an app that unlocks a plan
bought on the web (check the Seller Office policy text in phase 0).

### Revision 2026-11-17

- **Samsung is no longer the priority** (owner): phase 5 waits; phases 2 and 3 go first, iterating until Apple
  accepts a build.
- **Plaid Server is abandoned** (owner): no relay, hosted or at home. `../PLAID-SERVER` stays as an unused
  prototype; its brief is kept for the record.
