# 83. Samsung and LG TV apps delegated to contributors

Date: 2026-12-08

## Status

Accepted. Reopens LG webOS, listed as out of scope in the multi-platform brief (section 7). Builds on ADR 0059.

## Context

- The owner added two contributors to the repository: one builds the Samsung (Tizen) app in `samsung/`, the other an
  LG (webOS) app. Both use Claude Code, which reads `.claude/CLAUDE.md` and folder-level `CLAUDE.md` files.
- Until now, rules that kept production safe lived only in the owner's head or private notes: the Worker's free-plan
  CPU and request ceilings, one production database with no staging, `/api` never redirected, the pairing secret.
- Every client depends on one unversioned `/api/*` contract (brief, section 2). A TV app cannot be force-updated.

## Decision

- Each contributor owns one folder: `samsung/` (Tizen) and `webos/` (webOS). Both are plain web apps on the existing
  backend routes (`samsung/js/api.js` shows which), pairing with the secret flow below. `site/public/tv/` is the
  Samsung copy; where the webOS app is hosted is the owner's call. Whether the two share code is the contributors' call, recorded in an ADR.
- `backend/`, `site/`, `scripts/` and the Apple app stay with the owner. Contributors change them only through a
  pull request the owner reviews and deploys. Contributors work on branches; only the owner pushes to `main`.
- Contributors get no production secret, deploy right or remote database access.
- API changes are additive only. The routes the TV apps use are pinned by tests in `backend/test/worker.test.ts`.
- New TV clients pair with the secret flow of ADR 0066.
- The repository rules live in `.claude/CLAUDE.md` so every contributor's Claude reads them at start.

## Consequences

- Backend work needed by a TV app waits for the owner's review and deploy.
- Every new repeating request from a TV app counts against the free plan shared by all households (ADR 0063);
  pull requests state their cost per screen-hour.
- Store release of either TV app still needs the phase 5 gate of the brief (playback coverage, store certification).
