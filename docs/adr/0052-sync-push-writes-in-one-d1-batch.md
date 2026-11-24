# 52. Sync push writes in one D1 batch

Date: 2026-11-24

## Status

Accepted.

## Context

- After ADR 0051, Workers Logs showed `POST /api/sync/push` at 127–140 ms of CPU and 3.5 s of wall time, against a
  10 ms budget on Workers Free. The other routes stay at 0–6 ms.
- Apps push their whole library (~85 KB). The handler awaited 3–4 D1 queries per item, one after another: a
  tombstone read, then conditional deletes and an upsert. Each call costs CPU; hundreds of them overrun the budget.

## Decision

- The push collects every write and sends them in a single `env.DB.batch`, run in order inside one transaction.
- The per-item reads move into the SQL:
  - a write deletes only tombstones older than itself, then deletes legacy twins and upserts only
    `WHERE NOT EXISTS` a remaining (as new or newer) tombstone;
  - a deletion removes only rows not newer than itself, and records its tombstone only if no newer row is left.
- Reads that decide counts stay awaited before the batch: existing profiles (plan cap), deleted profiles, add-ons.
- The API contract and the merge rules are unchanged; tests pin them (newest write wins, a deletion as new or newer
  blocks a write, a newer write revives and clears the tombstone, uppercase twins are replaced, profile cap).

## Consequences

- One D1 round trip per push instead of hundreds: CPU and wall time drop.
- A push is now all-or-nothing: a failing statement rolls the whole push back instead of leaving it half applied.
- Edge case: with a legacy uppercase twin, a deletion now compares each row's own date instead of the first row's.
