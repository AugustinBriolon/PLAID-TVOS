# 28. Trailers in the YouTube app, extensions not tied to plans

Date: 2026-11-13

## Status

Accepted.

## Context

- Without an extension, the title page played the TMDB trailer inside Plaid. The stream came from YouTube's private
  player API, called as the Android YouTube client (`YouTubeStreamResolver`). This breaks YouTube's terms and
  App Store guideline 5.2.3 (no access to third-party media without authorization).
- Paid plans were sold as "5 extensions" (Pro) and "20 extensions" (Ultra). Selling more stream sources draws App
  Review's attention to them; the plans' real value is profiles, Apple TVs and cloud sync.

## Decision

- **Trailers open in the YouTube app.** The title page shows "Bande-annonce" when TMDB has a YouTube trailer; it opens
  `youtube://watch/<key>`. If the YouTube app is missing, an alert says to install it. `YouTubeStreamResolver`,
  the trailer stream item, the VLC audio companion option and `PlaybackSourcePolicy` are removed.
- **No extension cap per plan.** `PlanLimits` has no extension field; the app, the paywall, the portal and the
  admin console never show an extension count against a plan. The server keeps a silent anti-abuse ceiling.

## Consequences

- With no extension, "Lecture" explains how to add one; the trailer is still one click away.
- Trailer playback depends on the YouTube app being installed on the Apple TV.
- Plans differ only by profiles, Apple TVs, browser sessions, cloud sync and device renaming.
