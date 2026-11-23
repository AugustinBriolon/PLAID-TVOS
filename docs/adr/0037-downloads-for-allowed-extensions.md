# 37. Offline downloads for allowed extensions only

Date: 2026-11-23

## Status

Accepted. Follows [ADR 0035](0035-no-offline-downloads-in-iphone-1-0.md).

## Context

- iPhone 1.0 hides offline downloads: App Review guideline 5.2.3 forbids saving media from third-party sources
  without authorization, and the app cannot know whether a user's extension may be downloaded.
- Some sources can be saved: the Creative Commons "Plaid Démo" extension, or later a partner that owns its catalog.

## Decision

- The Worker keeps an allowlist of extension URL prefixes (`download_allowlist`, migration 0006), seeded with
  `https://plaid-tv.pages.dev/demo`, edited in the admin console and sent with the account (`downloadAllowlist`).
- Every stream carries the extension it came from (`StreamItem.extensionURL`, set by `MediaService`).
- The iPhone offers « Télécharger » only for a stream from an allowed extension: the menu entries appear when one
  of the profile's extensions is allowed, and the sources sheet shows the button on allowed streams only. A prefix
  matches whole path segments over https (`/demo` does not allow `/demo2`).

## Options considered

### Option A: server allowlist by extension prefix (chosen)

- Pros: Plaid decides what may be saved; changing it needs no new build.
- Cons: someone has to vouch for each allowed extension.

### Option B: a "my own content" switch per extension

- Pros: no list to maintain.
- Cons: self-declared; it would not convince App Review.

### Option C: keep downloads hidden

- Pros: no review risk.
- Cons: no offline viewing, even for content that may be saved.

## Consequences

### Positive

- Downloads come back with a reviewable rule: only sources listed by Plaid.

### Negative

- App Review may still refuse the feature; the list can then be emptied without a new build, which hides it.

### Neutral

- Files saved before an extension is removed from the list still play.

## References

- [App Review Guidelines 5.2.3](https://developer.apple.com/app-store/review/guidelines/#intellectual-property)
