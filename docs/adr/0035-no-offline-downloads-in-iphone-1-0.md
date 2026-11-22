# 35. No offline downloads in iPhone 1.0

Date: 2026-11-22

## Status

Accepted.

## Context

- The iPhone and iPad app can save a film or an episode from an extension's direct link for offline playback.
- App Review guideline 5.2.3 forbids apps that save or download media from third-party sources without
  authorization. Extensions are configured by the user; the app cannot know whether a source may be downloaded.
- The Apple TV app was approved; the iPhone app has not been reviewed yet. A 5.2.3 rejection would hold back the
  whole iPhone launch.

## Decision

- Version 1.0 hides every way to start a download (`OfflineDownloads.isOffered`): the "Télécharger" actions, the
  source sheet's button and the Téléchargements screen. Files a tester already downloaded still play.
- A later version brings downloads back only for extensions the server marks as allowing them, today the
  Creative Commons "Plaid Démo", reviewed on its own.

## Options considered

### Option A: hide in 1.0, server allowlist later (chosen)

- Pros: the first review is about the app, not about downloads; a later rejection only costs that feature.
- Cons: no offline viewing at launch.

### Option B: server allowlist from 1.0

- Pros: offline viewing at launch for allowed sources.
- Cons: App Review judges the capability; a rejection delays the whole launch.

### Option C: keep downloads from any extension

- Pros: no work.
- Cons: the most likely 5.2.3 rejection.

## Consequences

### Positive

- The iPhone build sent for review has no way to download from a third-party source.

### Negative

- iPhone users cannot watch offline until the allowlist ships.

### Neutral

- The download code stays in the app, unused, behind one constant.

## References

- [App Review Guidelines 5.2.3](https://developer.apple.com/app-store/review/guidelines/#intellectual-property)
- [ADR 0027](0027-web-managed-extensions-and-public-domain.md)
