# Titan OS TV app — instructions

Read the repository rules in `../.claude/CLAUDE.md` (contributors section) and ADR 0083 and 0085 first.

## What exists

- Plain HTML/JavaScript, no build step, no dependency, adapted from `samsung/`: `index.html`, `css/app.css`,
  `js/api.js` (backend calls), `js/app.js` (screens, exit question), `js/nav.js` (remote focus), `js/player.js`
  (`<video>` only).
- Hosted only: the API is on the page's own origin. No package, no signing.
- Keys: arrows 37–40, OK 13, Back 8 (Philips) and 461 (JVC), Play 415, Pause 19, Play/Pause 179, Stop 413,
  forward 417, rewind 412. Back is also Backspace: in the search field it erases until the field is empty.
- Back on the first screen must ask before leaving (Titan rule). Exit: `SmartTvA_API.exit()`, else `window.close()`.
- Pairing uses the secret flow (ADR 0066). Keep it.
- Engine down to Chromium 84 (Philips 2020–2022): no syntax or API newer than that without a check.

## Playback facts

- Titan OS lists MP4 (H.264/H.265; AAC, AC-3, E-AC-3), MPEG-TS and WebM for direct files. MKV and DTS are not
  listed. Measure with `scripts/probe-stream-formats.sh`, not from labels.

## Build and test

- No build. Desktop browser against a local Worker; then a real TV through DevView (`README.md`).
- `scripts/package-titanos.sh` copies the app to `site/public/titan/` (served at `plaidtv.com/titan/`). Commit both
  when you change the app; publishing the site is the owner's step. Do not write into `site/public/tv/` (Samsung's copy).
  `cd backend && npm test` fails (`test/tv-copy.test.ts`) when the copy and `titanos/` differ: rerun the script.
- Request cost: about ten Worker requests per screen, a pairing poll every 3 s while pairing.
