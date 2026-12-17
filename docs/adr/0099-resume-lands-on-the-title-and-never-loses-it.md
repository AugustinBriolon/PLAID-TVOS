# 99. A resumed title keeps its page under the player, and a series never loses its place

Date: 2026-12-17

## Status

Accepted. Amends the idle rule of the Apple TV controls in [ADR 0064](0064-credits-choices-and-safe-autoplay.md) and
[ADR 0074](0074-player-buttons-hand-the-focus-back.md).

## Context

The owner resumes a title from Accueil, Films or Séries, presses Menu, and lands on the whole home instead of the
title. They asked for that to change, and for an audit of resuming. They also reported controls that never leave the
Apple TV player.

Seven ways to lose one's place were reproduced by unit tests that failed before this change:

1. « Lecture » on a series whose last episode played was finished started S1:É1 again.
2. Watching an earlier episode again to its end removed the series from « Reprendre la lecture », although a later
   episode was in progress.
3. When the episode list failed to load as the player opened, finishing the episode queued nothing: the series left
   the row with episodes left to watch.
4. An entry saved under an episode's former number (ADR 0048), played before the launch migration reached it, started
   from zero and had no next episode.
5. A series saved under its other title id (IMDb, before ADR 0026) started from the first episode when played from a
   TMDB card.
6. The history keeps 200 entries, most recent first: a binge or an import pushed out films left halfway.
7. A source without byte ranges ignores the start position and plays from 0:00 (seen on the simulator: 0:11 instead
   of 2:00). The first save then replaced the resume point.

The controls stayed up for two reasons: the idle rule waited for the focus to leave the buttons (a choice of ADR 0064),
and its delay ran once. If the source took longer than 5 s to open, it expired during loading and never ran again.

## Decision

- **Resuming from a home page or the Top Shelf opens the title's page first, with the player over it.** Menu in the
  player shows the title page, Menu there comes back to the card that was pressed (to the billboard when the card is
  gone). A search for sources that fails or is left also ends on the title, where another source can be picked. Both
  apps. A title sent by « Lire sur… » is unchanged.
- That page waits for the player to close before asking the extensions, so a resume does not ask them twice at once.
- **`LibraryStore.nextUp(in:)` is the one rule for where a series goes on**, read from its own episodes: the last one
  played when unfinished, else the first one out after it not seen yet. « Lecture » uses it, names the episode, and
  the queue at the end of an episode uses it too.
- A missing episode list is asked again when the episode ends.
- Beyond 200 entries, the oldest finished titles go first, titles in progress last.
- When a source starts far before the position asked, the resume point is held until the viewer is past it.
  « Recommencer » still moves it back: it comes later than the first three seconds. The film does start from the
  beginning on such a source; only the place is kept.
- **The controls leave after 5 s without an action, wherever the focus is**, and the delay starts again when playback
  starts or resumes and when the focus moves. They stay while paused and during a scrub; the track list keeps its 15 s;
  with VoiceOver a focused button keeps them.

## Options considered

### Option A: push the title page before the player opens (chosen)

- Pros: ordinary navigation, so Menu needs no special case; covers a failed lookup and « Réessayer ».
- Cons: the title page loads its details while the player starts.

### Option B: push it when the player closes

- Pros: nothing loads during playback.
- Cons: the home shows for a moment, and the focus has to be moved twice.

### Option C: a button in the player that opens the title page or the episode list

- Cons: one more control, a new feature under the freeze (ADR 0095), and Menu would still land on the home. Dropped
  by the owner in favour of this change.

## Consequences

- One more Menu press to go from the player back to the home.
- A series whose next episode is not out yet leaves « Reprendre la lecture », and does not come back by itself on the
  day it airs: « Lecture » on its page then starts that episode. The row would need the air dates of every series.
- Leaving the app with the TV button can lose up to 10 s of position, and another screen may lag by a minute
  (ADR 0063). Unchanged.
- `ResumeReturnTests` replays the way back with the remote, on the local account of `scripts/resume-test-server.py`.
- Measured on the tvOS 27.2 simulator with remote events: controls hidden with the focus on a button 0/4 before, 4/4
  after; back to the title then to the card, film and series; the checks of ADR 0074 unchanged (8/8, 8/8, 4/4, 1/1,
  1/1, 1/1). The iPhone way back was seen on a simulator. Not yet run on a physical Apple TV.
