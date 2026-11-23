# 43. Saga pages without accent colours

Date: 2026-11-23

## Status

Accepted. Removes the per-saga accent colours added with the saga pages.

## Context

- Each curated saga had an accent colour, drawn as a short rule above the title and on the film numbers. The owner
  found the rule ugly.
- On iPhone the films sat in a three-column grid under a plain title: long titles were cut
  (« Star Wars, épisode I - La Mena… ») and nothing on the page showed the saga's artwork.
- On Apple TV the films sat in a grid under the artwork.

## Decision

- No colour per saga anywhere: the curated list keeps only the TMDB collection identifiers.
- iPhone: the saga's artwork at the top, 4:3, fading into the page, with the title and "9 films · 1977–2019" on it;
  the overview below; then "Dans l'ordre de sortie", one row per film with its poster, "Film 1 · 1977", the full
  title and three lines of its synopsis. The bar shows no title and iOS 26's top blur is turned off, so the
  artwork reads cleanly.
- Apple TV: the same hero without the rule, then one row of films in release order, number and year under each
  poster in the secondary grey. A long vertical list with synopses reads badly with a remote.
- A debug launch value `-plaidDebugTitle saga:<collection id>` opens a saga page, for the focus audit.

## Options considered

### Option A: artwork hero and films in order (chosen)

- Pros: the page reads as a story in order; full titles on iPhone; one neutral style for every saga.
- Cons: the iPhone list is longer to scroll than a grid.

### Option B: keep the grid, drop the rule only

- Pros: smallest change.
- Cons: titles still cut on iPhone, and the page still has no artwork there.

### Option C: tint the page with a colour taken from the artwork

- Pros: each saga keeps an identity.
- Cons: colours picked from artwork are often muddy, and the owner asked for less colour, not another kind.

## Consequences

### Positive

- One style for every saga, curated or not.

### Negative

- Nothing on the page distinguishes a saga except its artwork.

### Neutral

- The saga cards in the home rows are unchanged.

## References

- [ADR 0042](0042-brand-cards-show-the-logo-whole.md)
