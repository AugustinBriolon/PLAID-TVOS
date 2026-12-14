# 91. A reduced home upgrades itself and its diagnostic counts each catalog

Date: 2026-12-14

## Status

Accepted. Extends ADR 0057 (the home recovers by itself and says why it failed).

## Context

- Production, 2026-11-25 to 12-13 (`docs/audit/product-audit-2026-12-14.md`): one install in three got the reduced
  home that ADR 0057 fills from TMDB's weekly trending list (`home_failed` with `fb:…`), mostly 0 to 8 seconds after
  the very first open, and on some phones at launches days later.
- `fb:url:-1` (old builds) was not a network error: commit 76068b8 put `URLError(.unknown)` in place of a catalog
  task that never handed its answer back. Builds since 2026-12-10 say it directly: `fb:missing:f13`. Before
  2026-11-27 the same event read `fb:empty:r1:i20`, one answer collected out of thirteen. The trending request sent
  right after, to the same host, succeeded every time.
- The root cause is not found. It did not reproduce on a simulator (fresh install, app sent to the background while
  loading), and a cancelled enclosing task still returns every task group answer.
- A reduced home counted as loaded: `retry()` and the return to the foreground only reload a failed home, so the
  viewer kept the reduced page for the whole session.

## Decision

- **The reduced home upgrades itself.** While it is shown and the app is active, it asks the thirteen catalogs again
  10 seconds after it appeared and each time the app comes back to the foreground. As soon as one catalog answers,
  the full home (Top 10, popular rows, genre rows) replaces it. A failed attempt keeps the reduced home.
- **The diagnostic counts each catalog.** The code sent with `home_failed` (Worker limit: 24 characters of
  `[a-z0-9:_-]`) becomes `o<answered>m<missing>e<errors>t<seconds><state>:<first error>`, for example
  `fb:o0m13e0t4b:missing`: catalogs that answered, that never handed an answer back, that threw; seconds since the
  first home of this launch was created (capped at 999); the app's state when the catalogs gave up (`a` active,
  `i` inactive, `b` background); then the first error as before, or, when every catalog answered with nothing,
  `n<answers holding titles>i<titles>` (was `empty:r…:n…:i…`, which no longer fits). A failed home uses the same code without `fb:`.
- **The upgrade reports its outcome** under the same event: `up:ok:t<seconds>` when the full home replaced the
  reduced one, `up:<diagnostic>` when it did not. Each distinct code is sent once, not once per attempt.
- No Worker change: the event, the route and the code's shape are unchanged.

## Consequences

- A viewer who lands on the reduced home sees the full one within seconds once TMDB answers, without relaunching.
- The next builds tell whether the catalogs give up while the app is in the background (a launch iOS makes before
  the viewer opens it) and whether the answers are missing or failing. Read them before looking for the root cause.
- Each upgrade attempt costs at most thirteen TMDB requests (direct to TMDB, not the Worker) and only on a reduced
  home; the Worker receives at most one event per distinct code.
- Old codes (`fb:url:-1`, `fb:missing:f13`, `other:f14`) stay in the table; queries on `fb:%` keep working.
