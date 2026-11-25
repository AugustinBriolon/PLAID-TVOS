# Launch day checklist

The day iPhone 1.1 and Apple TV 1.2 are both approved (`asc versions list --app 6834354595` shows
`PENDING_DEVELOPER_RELEASE`). The sandbox switch is already on (set 2026-11-25, with the owner's e-mail in `APPLE_SANDBOX_EMAILS`); nothing else
to prepare.

## 1. Release

```bash
asc versions release --version-id 4948e2a9-801a-47ab-b9b4-beac54831a74 --confirm
```

```bash
asc versions release --version-id 179d9b7b-d00b-42ca-b5d8-dc926bbb2ff2 --confirm
```

## 2. Buy once for real

With the App Store build on the iPhone (not TestFlight) and your account: buy « Pro mensuel ». Telegram must say
« Nouvelle vente », mode « Réel », and the account turn Pro. Then cancel it in Settings → Apple account →
Subscriptions. If Pro does not unlock: `cd backend && npx wrangler tail` while buying again shows why.

## 3. Submit the next versions

Bump `MARKETING_VERSION` in `project.yml` (PlaidMobile 1.2, Plaid and PlaidTopShelf 1.3), upload both builds, create
the versions with `--copy-metadata-from`, apply `app-store-page.md`, retake the iPhone and iPad screenshots, submit.
