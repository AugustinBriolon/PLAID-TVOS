# 80. Posters of titles already seen fade in rows and grids

Date: 2026-12-08

## Status

Accepted. Builds on [ADR 0045](0045-seen-titles.md) (« Déjà vu »).

## Context

Plaid knows which titles a profile has seen (finished, marked « Déjà vu », or imported from Letterboxd), but rows and
grids showed them like any other poster, so a viewer looking for something new scanned past films they had already
watched. Letterboxd, Apple TV App of the Year 2026, lets its viewers fade the posters of films they have seen; the
idea fits Plaid without copying its interface.

## Decision

- On Apple TV, `PosterCard` fades a seen title to `Theme.Card.seenOpacity` and shows the `WatchedBadge` check in its
  corner, so the state does not rely on brightness alone; VoiceOver reads « Vu ». The focused poster is shown whole.
- Whether a title is seen comes from one environment value, `posterIsSeen`, set at the app root from `LibraryStore` and
  the setting: every row and grid follows it without each screen passing it down, and `PosterCard` stays testable by
  setting the value.
- Réglages › Métadonnées › « Griser les titres vus », on by default.
- On iPhone and iPad, `MobilePoster` and the poster grids use the same `seenPosterFade` modifier with a smaller
  check; Réglages › « Griser les titres vus », on by default, under « Masquer les spoilers ».

## Consequences

- A seen title is matched by the poster's own id only; a title seen under its IMDb id and shown under its TMDB id stays
  bright, as the « Déjà vu » menu already handles aliases only on the title page.
