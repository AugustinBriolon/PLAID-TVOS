# 85. A Titan OS TV app, as a hosted web app

Date: 2026-12-09

## Status

Proposed. Adds Titan OS (Philips 2020+, JVC, Sharp TVs) to the TV web apps of ADR 0083. Not in the multi-platform
brief: a store release needs the same gate as Samsung (playback coverage measured first).

## Context

- Titan OS runs third-party apps as **hosted HTML5 apps**: the partner gives a URL, Titan loads it in its Chromium
  engine. No package, no signing, no manifest (docs.titanos.tv: Publishing, Submit app).
- Engines: Chromium 84 on Philips 2020–2022, 112 on Philips 2023–2024, 122 on 2025+ models. Apps run at 1920×1080
  or 1280×720 (some JVC models are 720p only) (Platform versions).
- Remote: arrows 37–40, OK 13, Back **8** (Philips) or **461** (JVC), Play 415, Pause 19, Play/Pause 179, Stop 413,
  forward 417, rewind 412. No key registration. Back on the first screen must ask before leaving; exit is
  `SmartTvA_API.exit()` where it exists, else `window.close()` (Navigation, Remote control).
- Playback is the `<video>` element only. Direct files: MP4 (H.264/H.265 with AAC, AC-3, E-AC-3), MPEG-TS, WebM.
  **MKV and DTS are not listed** (Media specifications). Most extension files are MKV: the share of playable titles
  is likely below Samsung's 75 % (AVPlay reads MKV, `<video>` may not).
- Publishing: Partner Portal (`partners.titanos.tv`), test URL + test credentials + assets, intake test then full QA
  (2–4 weeks), release only once business terms are agreed with Titan. No emulator: testing is on a TV through the
  DevView app, debugging through `chrome://inspect`.
- The Samsung app (`samsung/`, ADR 0059) is already a plain web app on the same backend routes.

## Decision

- `titanos/`: a copy of the Samsung app, adapted, no build step and no dependency. Its own folder rather than shared
  code: the two differ in player (AVPlay vs `<video>`), keys and exit, and ADR 0083 keeps one folder per platform.
- Changes from `samsung/`:
  - keys: Back 8 and 461 (27 kept for a desktop browser); Play/Pause 179; no Tizen key registration. Back is
    Backspace on a Philips remote, so in the search field it erases while there is text and leaves once it is empty;
  - an exit question on the first screen (« Voulez-vous quitter Plaid ? »), « Quitter » focused;
  - `<video>` only; a file the TV cannot read says the format is the likely cause;
  - pairing with the secret flow of ADR 0066 (`secure: true`, `pollSecret` sent as `secret`); the device is named
    from the user agent (« TV Philips », « TV JVC », « TV Sharp », else « TV Titan OS »);
  - API on the page's own origin: Titan only loads hosted pages.
- No Titan SDK for now: the key codes above cover every brand the docs list, and the SDK is not required. It comes
  back with text-to-speech (accessibility) or brand-specific keys.
- Hosting: `plaidtv.com/titan/`, served static like `/tv/` (Samsung's copy), so the page shares the API's origin.
  `scripts/package-titanos.sh` copies `titanos/` to `site/public/titan/`; `_routes.json` only gains `/titan` and
  `/titan/*` in its exclusions (no Worker route uses them). Nothing existing changes. Publishing the site stays the
  owner's step. The test URL given to Titan is that address.

## Consequences

- Same limits as the Samsung test app: no profiles, « Ma liste », resume, sync, subtitles or track choice.
- Request cost unchanged from Samsung: about ten Worker requests per screen, plus one pairing poll every 3 s while the
  pairing screen is open (at most 10 minutes).
- Before submitting to Titan: measure the share of titles with an MP4/WebM file and a non-DTS track
  (`scripts/probe-stream-formats.sh`), check on a real TV through DevView (Chromium 84 included), and agree terms
  with Titan's business team. Titan's docs say nothing about apps that play sources the viewer adds; ask them early.
