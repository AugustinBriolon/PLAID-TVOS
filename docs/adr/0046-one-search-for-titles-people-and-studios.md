# 46. One search for titles, people and studios

Date: 2026-11-23

## Status

Accepted.

## Context

- Search ran two TMDB searches, films and series, and showed them in two blocks. Typing an actor, a director or a
  studio found nothing about them.
- Person pages listed talk-show guest spots (« Self ») and one-episode cameos among a person's work, ranked by the
  popularity of the show: Tom Hanks opened on The Simpsons and late-night shows.

## Decision

- One call to TMDB's `search/multi` gives films, series and people in TMDB's order of relevance, plus
  `search/company` for studios (`MediaService.searchAll`).
- The results mix films and series; a filter splits them: Tout · Films · Séries · Personnes.
- When the query names a person (their full name, accents and case ignored, or the start of the name when a person
  is TMDB's first result), their works come first under « Avec … », « Réalisé par … » or « Écrit par … ». A director's
  spotlight keeps what they directed or created.
- When the query names a studio and no title has that name, the studio's card (opening its catalog) and its films
  come first: « Dune » stays the film, not a studio called « Dùne ».
- The person a query names is not shown: only their works are, under the heading. People appear under the
  « Personnes » filter alone. Studios keep a row. (Owner's request, same day: a portrait above the results read as
  noise.)
- Titles are ranked by how well known they are, multiplied when their name or original name is close to the query
  (the same name ×20, starts with it ×8, holds it as a word ×3). A close name alone does not win: « spirited away »
  is first the Ghibli film, known in French as « Le Voyage de Chihiro ». Titles without a poster go last. A
  namesake person or studio with no works is ignored.
- Studios also get their own row. Searching stays one debounced task; a newer query wins.
- A person's work leaves out self appearances and series where they are in two episodes or fewer, on the search
  spotlight and on person pages alike.

## Options considered

### Option A: `search/multi` plus a spotlight (chosen)

- Pros: one request for titles and people, TMDB's own relevance, the works someone made without leaving search.
- Cons: a second request for the spotlight's works.

### Option B: keep per-type searches and add a people search

- Pros: smaller change.
- Cons: three requests, and films and series stay apart.

## Consequences

### Positive

- « Christopher Nolan » shows his films; « Pixar » shows the studio and its films.

### Negative

- The name rules are heuristics: a query that is both a common word and a person may put that person first.

### Neutral

- Services without `searchAll` (tests) fall back to the per-type searches.

## References

- [ADR 0045](0045-seen-titles.md)
