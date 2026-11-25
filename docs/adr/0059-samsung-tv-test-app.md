# 59. A first Samsung TV app, as a web app

Date: 2026-11-25

## Status

Accepted. Reopens phase 5 of the multi-platform brief for a test build only; the phase 0 gate (ADR-less evidence
of 2026-11-15) is still unmet for a store release.

## Context

- The owner has a tester with a Samsung TV and wants the latest Apple TV app on it. Nothing existed for Samsung:
  phase 0 measured that 75 % of titles have a file a 2023+ Samsung TV can play, below the 80 % gate, and the
  owner paused Samsung on 2026-11-17.
- A Tizen app is a web app (HTML, JavaScript) zipped as a `.wgt`. Installing one on a retail TV needs a Samsung
  certificate tied to that TV, made with a Samsung account; a remote tester cannot easily do that.

## Decision

- `samsung/`: a plain HTML/JavaScript app, no build step, no dependency. Catalog, search, title pages with
  seasons and episodes, pairing with the existing device code flow, sources from the account's extensions
  (`/api/account` → `addons`), playback with Samsung's AVPlay when installed and the browser's `<video>` elsewhere.
  Navigation with the remote's arrows, OK and Back (key 10009).
- The same files are served at `plaid-tv.pages.dev/tv/` (static, excluded from the Pages function), so a tester
  can use the TV's browser without installing anything.
- TMDB goes through a new read-only Worker route, `GET /api/tmdb/<path>`, which adds the key
  (`TMDB_API_KEY` secret) and allows only the endpoints the app uses: the key never ships in a web page.
- Sources whose description names DTS, TrueHD or FLAC without an AC-3/E-AC-3/AAC track are listed last with a
  warning: a 2023+ Samsung TV plays them without sound.

## Consequences

- No profiles, « Ma liste », resume or sync, subtitles or track choice in this version.
- The relay counts against the Worker's free requests (about ten per screen) and costs almost no CPU.
- The `.wgt` is unsigned; signing stays a manual step (`samsung/README.md`).
