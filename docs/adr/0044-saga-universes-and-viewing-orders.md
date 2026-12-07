# 44. Saga universes and viewing orders

Date: 2026-11-23

## Status

Accepted.

## Context

- A saga page listed its TMDB collection in release order. For many sagas that is not the order a fan watches
  in: Star Wars came out IV-VI before I-III, The Hobbit is set before The Lord of the Rings, Marvel's films and
  series form one timeline.
- A first version added a story order per collection and showed bugs: the Avengers page listed 6 films in release
  order and 68 Marvel titles in story order; The Lord of the Rings left The Hobbit and The War of the Rohirrim out
  of its release order; The Rings of Power was missing.
- The owner's Matrix order is a recommended first viewing, not a chronology. It grades each work (essential,
  bonus…) and includes The Animatrix's shorts and two games.
- TMDB has no in-universe order, and a title typed by hand can carry the wrong identifier or date.

## Decision

- A saga with its own order is a universe (`SagaTimeline`): one set of titles (films, series or seasons, shorts,
  specials, games), its own name when wider than its collection (« Univers Marvel », « La Terre du Milieu »), an
  optional overview, a label for its order (« Ordre de l'histoire » for a chronology, « Ordre conseillé » for a
  first viewing) and the source of that order.
- Both views show the same set: release order sorts it by date, ties keep the universe's order. A test checks it.
- The orders live in `scripts/saga-timelines/universes.json`. `generate.py` fetches every title from TMDB, takes
  its release date (a season's air date for a season), leaves out anything not released yet, and writes
  `Sources/Models/SagaTimelineData.swift`. Nobody types an identifier or a date into Swift.
- Games are shown in their place with their summary, marked « Jeu vidéo »; they open nothing.
- The Hobbit and The Lord of the Rings collections open the same Middle-earth page; the home row keeps one card.
- Universes on 2026-11-23: Star Wars (films only), Univers Marvel (Marvel Studios films, series and specials,
  Netflix series left out), La Terre du Milieu (with The Rings of Power), Matrix, Harry Potter with Fantastic
  Beasts, Fast & Furious, Indiana Jones, Alien, Hunger Games, Mad Max, John Wick. Dune, Jurassic Park, James Bond
  and the other curated sagas keep their single release order: the story follows it. Terminator and X-Men have
  rival timelines with no agreed order and are left alone. Spider-Man: Brand New Day is out of the Marvel order
  until Marvel places it.

## Options considered

### Option A: universes generated from a checked specification (chosen)

- Pros: both views always agree; identifiers and dates come from TMDB; a new release is one line in the JSON and a
  run of the generator.
- Cons: a new release still needs an app update.

### Option B: serve the orders from the Worker

- Pros: updated without App Review.
- Cons: a backend route, a cache and an offline fallback for data that changes a few times a year.

### Option C: keep orders per TMDB collection

- Pros: no new concept.
- Cons: the bugs above: a universe is wider than any one collection.

## Consequences

### Positive

- Each of these sagas reads like a fan's watch list: complete, in order, graded where it matters.

### Negative

- Orders are editorial: someone must update the JSON when a title comes out (the Marvel list on marvel.com is the
  reference to follow).
- A title the user's extensions cannot play still appears, as everywhere else in the app.

### Neutral

- Sagas without a universe keep the page of ADR 0043.

## Amendment 2026-12-07: one count on the card and the page

The owner saw a saga card announce fewer films than its page then listed. The card showed TMDB's collection count
(3 for The Lord of the Rings), while the page of a collection that opens a universe lists the universe (8 titles with
The Hobbit and the series). The card, the page's header and the iPhone saga page now share one label
(`SagaCollection.titleCountLabel`, `SagaTimeline.countLabel`): the universe's entries, « titres » when they mix forms,
« films » otherwise. Once the page has loaded, its header counts the titles it actually lists (a title TMDB did not
return is left out). Left as is: a universe title TMDB does not return still counts on the Home card, which does not
load every title.

## References

- [ADR 0043](0043-saga-pages-without-accent-colours.md)
- marvel.com, "See the Complete MCU Timeline on Disney+", 2026-10-22
- StarWars.com, "Star Wars Movies and Series Viewing Guide"
