# 76. Plaid's event notices come from a list signed offline, held to limits the app enforces

Date: 2026-12-06

## Status

Accepted. Extends [ADR 0075](0075-local-new-episode-reminders.md) (local « new episode » reminders).

## Context

The owner wants to announce event films and popular series without shipping an app update each time. A channel that
reaches every viewer's lock screen is the most valuable target the app has: whoever can write to it can phish every
user. The backend runs on the Workers Free plan (10 ms of CPU, 50 subrequests per request), which rules out a push
fan-out with one APNs request per device, and push tokens would be a new kind of data leaving the device.

Guideline 4.5.4 (2026-10-16) forbids promotional notifications unless the viewer explicitly opted in through consent
wording in the app's UI, and requires a way to opt out in the app.

## Decision

- **Delivery.** The backend serves one public list at `GET /api/editorial` (no account, cached five minutes). The iPhone
  reads it when the app comes forward, at most every six hours, and plans the notices as local notifications next to
  the episode reminders (`ReminderCenter`). Nothing about the viewer is sent: « followers only » notices are matched
  against the followed titles on the device.
- **Signature.** The list is signed offline with an Ed25519 key kept in the owner's login Keychain
  (`scripts/editorial/publish.mjs`). The apps pin the public key (`EditorialFeed.trustedKeys`) and verify the stored
  list again every time they read it. The Worker checks the same key before storing, so a stolen admin password cannot
  even store a list. Signing is never done in the admin web page: a compromised server could serve a page that steals
  the key when it is picked.
- **Freshness.** A list older than the last one accepted is refused, on the device and on the server, so a replayed
  list cannot bring back a withdrawn notice. Publishing an empty list withdraws every pending notice.
- **Limits the app enforces even on a signed list**, which bound what a stolen key could do: no link or web address in
  the text, 60 and 160 characters, 9:00 to 21:00 only, within 30 days, at most one a day, three in any seven days and
  eight pending; a tap only opens a TMDB title page. Events are `passive` and silent. Episode reminders keep 52 of
  iOS's 64 pending slots, events 8.
- **Consent (4.5.4).** « Événements Plaid » is its own switch, off by default, on a Notifications page opened from the
  bell on Ma liste, with the consent wording under it and the opt-out in the same place. The permission is asked with
  `providesAppNotificationSettings`, so the system settings link to that page too.

## Consequences

- Publishing needs this Mac (or a copy of the key): there is no editor in the admin portal, by design. Losing the key
  means a new app build with a new pinned key; `trustedKeys` takes a second key to rotate ahead of time.
- A notice reaches only iPhones that opened the app after it was published, and fires at the hour on the viewer's own
  clock. Real push can come later if reach matters more than the free plan.
- No new data leaves the device: App Privacy is unchanged.
