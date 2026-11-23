# 45. « Déjà vu »: titles seen elsewhere

Date: 2026-11-23

## Status

Accepted.

## Context

- "Pourrait vous plaire" (ADR 0031) learns from what a profile watched in Plaid and from "J'aime" / "Je n'aime pas".
  A film seen at the cinema or elsewhere is unknown to it: it keeps being suggested and never seeds anything.
- The owner asked for a "déjà vu" option on title pages, and later a Letterboxd import, which needs the same notion.

## Decision

- « Déjà vu » sits with "J'aime" and "Je n'aime pas" (`FeedbackButtons`): in the title page's menu on both apps and in
  the long-press menu of a "Pourrait vous plaire" poster. « Pas encore vu » undoes it.
- A seen title is stored as a finished play of the title itself (`LibraryStore.markSeen`, a progress with no
  episode, position = duration). Nothing new is stored or synced: progress already syncs between screens, is
  excluded from the suggestions and seeds them like a film watched to the end. For a series it marks the series, not
  its episodes.
- Undoing removes that progress under every id the title is known by (TMDB and IMDb), with the same deletion
  record as "Reprendre la lecture", so the other screens drop it too.

## Options considered

### Option A: a finished progress (chosen)

- Pros: no new data, no new sync, the recommender needs no change.
- Cons: a seen film counts as "watched in Plaid" in places that read progress.

### Option B: a separate « seen » list synced on its own

- Pros: keeps "watched here" and "seen elsewhere" apart.
- Cons: a new store, a new sync channel and a new input for the recommender, for no visible difference.

## Consequences

### Positive

- One tap teaches the suggestions about everything seen outside Plaid.

### Negative

- A series marked seen keeps its episodes unwatched.

### Neutral

- The Letterboxd import marks films the same way.

## References

- [ADR 0031](0031-local-recommendations-from-watch-history.md)
