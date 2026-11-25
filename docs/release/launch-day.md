# Launch day checklist

To run the day both iPhone 1.1 and Apple TV 1.2 are approved. Commands run from `PLAID-TVOS/`; app id `6834354595`.
Every step that publishes or charges anything waits for the owner's go-ahead.

| Version | Id | Release type |
|---|---|---|
| iPhone/iPad 1.1 | `4948e2a9-801a-47ab-b9b4-beac54831a74` | manual |
| Apple TV 1.2 | `179d9b7b-d00b-42ca-b5d8-dc926bbb2ff2` | manual |

## 1. Check both are approved

```bash
asc versions list --app 6834354595 --output table
```

Both must read `PENDING_DEVELOPER_RELEASE`. If one was rejected, stop here: read the message
(`asc web review show --app 6834354595`) and fix that first. Releasing one without the other is possible but the
launch offer and the descriptions speak of both.

## 2. Back up the database

```bash
cd backend && npx wrangler d1 export plaid-db --remote --output ../../backups/plaid-db-$(date +%F)-launch.sql
```

## 3. Close Sandbox to everyone but App Review

```bash
cd backend && npx wrangler secret put APPLE_REJECT_SANDBOX
```

Value `1`. From then on a TestFlight purchase no longer unlocks a plan, except for `review@plaid-tv.app` (App Review
buys in Sandbox for every later version) and the e-mails in `APPLE_SANDBOX_EMAILS`. To keep testing purchases from
TestFlight with your own account:

```bash
cd backend && npx wrangler secret put APPLE_SANDBOX_EMAILS
```

Undo, if purchases misbehave: `cd backend && npx wrangler secret delete APPLE_REJECT_SANDBOX`.

## 4. Release

```bash
asc versions release --version-id 4948e2a9-801a-47ab-b9b4-beac54831a74 --confirm
```

```bash
asc versions release --version-id 179d9b7b-d00b-42ca-b5d8-dc926bbb2ff2 --confirm
```

The versions turn `READY_FOR_DISTRIBUTION`; the App Store shows them within minutes to a few hours.

## 5. One real purchase, end to end

On the iPhone, with the App Store build (delete the TestFlight one first) and your own account:

1. Buy **Pro mensuel** (3,99 €), the cheapest plan.
2. Telegram shows « 🧾 Plaid · Nouvelle vente », mode « Réel ».
3. The admin overview counts one more real sale; your account reads Pro.
4. The Apple TV and the iPad, signed in to the same account, show Pro within a minute.
5. On the iPad, « Restaurer les achats » keeps Pro.
6. Cancel the subscription in Settings → Apple account → Subscriptions; ask for a refund at
   reportaproblem.apple.com if you want the 3,99 € back.

If the purchase does not unlock Pro: `cd backend && npx wrangler tail` while buying again shows the reason.

## 6. Smoke test what people get

- iPad, fresh install from the App Store, signed out: the home loads, a title page opens, the demo account plays
  Big Buck Bunny.
- Apple TV, App Store build: same.
- The admin overview: « Accueils en échec » stays at 0 or shows a reason to look into.

## 7. Submit the next versions

The builds already in TestFlight (iPhone 202611251356, Apple TV 202611251400) carry the fixes of 2026-11-25 but are
numbered 1.1 and 1.2, which are now released: new builds are needed.

1. In `project.yml`, set `MARKETING_VERSION` to `1.2` for PlaidMobile and `1.3` for Plaid and PlaidTopShelf, then
   `xcodegen generate`, then `PLATFORM=iOS scripts/release-testflight.sh` and `scripts/release-testflight.sh`.
2. Retake the iPhone and iPad screenshots (home with the Top 10, a saga page, a title page, search, profiles).
3. Create the versions:

   ```bash
   asc versions create --app 6834354595 --version 1.2 --platform IOS --release-type MANUAL --copy-metadata-from 1.1
   ```

   ```bash
   asc versions create --app 6834354595 --version 1.3 --platform TV_OS --release-type MANUAL --copy-metadata-from 1.2
   ```

4. Apply `app-store-page.md` as written: name, subtitle, keywords, descriptions; release notes from `git log` since
   the released builds, under the rules of `iphone-1.1-appletv-1.2.md`.
5. Attach the new builds, keep the review notes (demo account, extensions, downloads), submit both.

## 8. The first 48 hours

- Telegram: sales, reports, crashes, ceilings reached.
- Admin: the « Signalements » board and « Accueils en échec ».
- `cd backend && npx wrangler tail` if anything looks off; Workers Logs keep the history.
