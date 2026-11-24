# 51. Peppered password hashing for Workers Free

Date: 2026-11-24

## Status

Accepted.

## Context

- The `plaid-api` Worker runs on Workers Free: 10 ms of CPU per invocation, error 1102 beyond.
- Over 24 h, ~7.4 % of requests failed at exactly 10 000 µs, and invocations used 80–150 ms of CPU.
- An audit found one hot spot: PBKDF2-SHA256 at 100 000 iterations, run by register, login, password change (twice)
  and the admin password reset. Everything else costs under 0.05 ms (token HMAC, page rendering, JSON).
- Verifying a stored hash needs its full iteration count, so the cost cannot be cached away.
- The owner does not want a paid plan (Workers Paid, 5 $/month, would lift the limit to 30 s).

## Decision

- New hashes are `pbkdf2p$5000$<salt>$<hash>`: PBKDF2-SHA256, 5 000 iterations, over `HMAC-SHA256(PASSWORD_PEPPER, password)`.
- `PASSWORD_PEPPER` is a Worker secret (`wrangler secret put PASSWORD_PEPPER`), never stored in D1.
- Legacy `pbkdf2$100000$…` hashes stay valid. A successful login rewrites them in the new format, so each account
  pays the 100k cost once more, then never again. A failed login rewrites nothing.
- HMAC keys (session tokens, pepper) are imported once per isolate and cached.
- Workers Logs (`[observability]`) are enabled to measure CPU per route.

## Consequences

- Login, register and password changes fit in the Free CPU budget once accounts are migrated.
- A leak of D1 alone gives nothing crackable: the pepper is missing. A leak of D1 and the Worker secrets together
  is 20× cheaper to brute-force than before (5k vs 100k iterations), below the OWASP recommendation.
- Losing `PASSWORD_PEPPER` invalidates every migrated password: it must be kept in a password manager. Rotating it
  requires every user to reset their password.
- Until an account logs in once, its login can still exceed 10 ms and fail with 1102; a retry succeeds most of the time.
- If 5 000 iterations still exceed the budget in production (`wrangler tail`), lower the constant: stored hashes keep
  their own iteration count, so this needs no migration.
