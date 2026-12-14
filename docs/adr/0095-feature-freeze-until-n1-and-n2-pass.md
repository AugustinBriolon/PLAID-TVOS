# 95. No new feature until the first five minutes work, and a script says when that is

Date: 2026-12-14

## Status

Accepted. Puts bet N4 of `docs/audit/product-audit-2026-12-14.md` into practice.

## Context

- The audit counted 453 commits and 90 ADRs in 30 days for 6 accounts and no real sale. New installs mostly fail
  before any feature matters: on 2026-12-14, over the last 14 days, 13 of 45 new installs had a degraded home (N1)
  and 0 of 19 anonymous iPhone installs played a title within 24 h (N2).
- N4 said « feature freeze until N1 and N2 pass » with no way to tell when they pass and nothing that reminds a
  working session of the rule. Picture in picture (ADR 0094) shipped the same day the freeze was written.

## Decision

- Until N1 and N2 both pass, the Apple apps get no new screen and no new feature. Allowed: bug fixes, measurement,
  and the work of bets N1–N3.
- The rule lives in the project `.claude/CLAUDE.md`, so every session sees it. A request that breaks it is said to
  break it, and done only on the owner's explicit go; it is then listed under N4 in the audit.
- `backend/scripts/bets-check.ts` reads production (one read-only D1 query) and prints both bets against their
  thresholds, over installs first opened in the last 14 days, the last day left out so each install had 24 h:
  - N1: installs with a `home_failed` event, recoveries (`up:ok…`, ADR 0091) excluded, ≤ 5 % of new installs.
  - N2: anonymous iPhone installs with a `first_play` within 24 h of `first_open` ≥ 40 %.
  An empty window fails. The pure part is tested in `backend/test/bets-check.test.ts`.

## Consequences

- The freeze ends on a number anyone can rerun, not on a feeling.
- The owner's, testers' and App Review's devices count as installs; at our volume one device moves a bet by a few
  points. Read the table with the counts, not only the result.
- N2 may not pass without a source Plaid provides itself (the own-media bet); the freeze can then last until that
  bet is decided.
