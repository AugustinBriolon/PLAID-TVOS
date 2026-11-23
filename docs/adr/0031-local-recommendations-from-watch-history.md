# 31. "Pourrait vous plaire": local recommendations from the watch history

Date: 2026-11-22

## Status

Accepted. Opinions sync with the account since [ADR 0040](0040-likes-sync-with-the-account.md); the ranking stays on the device.

## Context

- Home rows were the same for every profile: Top 10, genres, curated lists.
- A profile's history is already on the device (`LibraryStore`: progress per title), and every title page request
  already returns TMDB's recommendations for that title (`append_to_response=recommendations`, ADR 0026).
- The owner wants a first version on iPhone and Apple TV where a suggestion can be marked liked or disliked.

## Decision

- **Seeds, not a model.** Up to 6 titles seed the row: liked titles first (weight 1.5), then the most recently
  watched ones (at least 20 % of a film or an episode; weight decreasing with recency). A disliked title never seeds.
- **Candidates are TMDB's recommendations of each seed.** One `fetchDetails` per seed, kept in memory for the
  session; no new endpoint, no extra service.
- **Ranking is a pure function** (`Recommender.rank`): each seed adds `seed weight × position weight` to the
  titles it suggests, so a title several seeds agree on rises. Watched, liked, disliked and seed titles are left
  out, by id and by type + name (the same title can carry a TMDB id in one place and an IMDb id in another).
  Twenty titles at most. No seed means no row: nothing is shown rather than a filler list.
- **Feedback is stored per profile on the device** (`StorageKey.feedback`, `FeedbackEntry` with its date),
  written by `LibraryStore.setFeedback`; giving the same opinion twice withdraws it. It is erased with the
  profile. "J'aime" / "Je n'aime pas" are offered by a long press on a tile of the row and by two buttons on
  every title page (`FeedbackButtons`, shared by both apps).
- **Not synced yet.** Account sync needs a table and a change to the sync payload; the date on each entry is there
  so it can be added later without migrating what profiles already said.

## Consequences

### Positive

- No personal data leaves the device for this feature; TMDB only sees title page requests it would see anyway.
- The ranking is unit-tested without the network.

### Negative

- Opinions do not follow the account to another device until sync is added.
- Quality is bounded by TMDB's recommendations: a profile with one unusual title gets that title's neighbours.
- Up to 6 title requests when the row is first built in a session.
