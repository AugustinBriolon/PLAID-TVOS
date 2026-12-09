# Samsung TV app (Tizen) — instructions

Read the repository rules in `../.claude/CLAUDE.md` (contributors section) and ADR 0059 and 0083 first.

## What exists

- Plain HTML/JavaScript, no build step, no dependency: `index.html`, `css/app.css`, `js/api.js` (backend calls),
  `js/app.js` (screens), `js/nav.js` (remote focus), `js/player.js` (AVPlay when installed, `<video>` in a browser).
- Remote: arrows, OK, Back (key code 10009).
- Backend calls (`js/api.js`): `GET /api/tmdb/<path>`, `POST /api/device/code`, `POST /api/device/poll`,
  `GET /api/account` (its `addons` list). Streams come straight from each extension: `<base>/stream/<type>/<id>.json`.
- `api.js` picks the API host: same origin when served over http(s) (`plaidtv.com/tv/`), else `https://app.plaidtv.com`.
- Not done yet (ADR 0059): profiles, « Ma liste », resume and progress sync, subtitles and audio track choice,
  purchases. Each of these reuses an existing Apple-app route; read how the Apple app calls it
  (`Sources/Services/Sync/`) before writing yours.

## Known debt

- Pairing uses the code-only poll. Move to `{"secure": true}` + `secret` (ADR 0066) before any public release.

## Playback facts (from data, not guesses)

- A 2023+ Samsung TV plays DTS / TrueHD / FLAC-only files without sound: such sources are listed last with a warning.
- Phase 0 measured about 75 % of titles with a file these TVs can play (`docs/superpowers/specs/2026-11-15-phase-0-evidence.md`).
  Check a source's real formats with `scripts/probe-stream-formats.sh`, not its label.

## Build and test

- `scripts/package-samsung.sh` writes `dist/Plaid-Samsung.wgt` (unsigned) and the copy in `site/public/tv/`.
  Commit both when you change the app; publishing the site is the owner's step. `cd backend && npm test` fails
  (`test/tv-copy.test.ts`) when the copy and `samsung/` differ: rerun the script, never edit `site/public/tv/`.
- Quick check: open `index.html` through a local server in a desktop browser (arrow keys work), pointed at a local
  Worker. Real check: the TV's browser at `https://plaidtv.com/tv/` after the owner publishes, or a signed install
  (`README.md`).
- Watch the request count per screen-hour (repository rules): today about ten Worker requests per screen.
