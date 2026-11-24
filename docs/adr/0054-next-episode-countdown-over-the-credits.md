# 54. Next-episode countdown over the credits

Date: 2026-11-25

## Status

Accepted.

## Context

- « Épisode suivant » was a button inside the player controls during the last 60 seconds, so it was only seen when
  the controls happened to be up. At the very end the next episode started without warning.
- The owner wants a card that appears on its own over the end credits and fills up, the next episode starting when
  it is full.

## Decision

- `UpNext` (pure, shared by both players) places the credits:
  - the last chapter in the second half of the file whose name reads like credits (« Ending », « ED », « Credits »,
    « Outro », « Générique de fin », « Staff roll »); libVLC gives the chapters of Matroska files;
  - else 60 seconds before the end.
- From there a sober card « Épisode suivant » shows whether the controls are up or not. Its red fill grows over the
  10 seconds the viewer actually plays from the moment it appears, not from the credits start: jumping into the
  middle of the credits still gives the full 10 seconds, a pause holds it, a jump forward does not fill it. Full, it
  starts the next episode. Going back before the credits hides it and resets it.
- Dismissing it (× on iPhone, Menu on Apple TV) lets the credits play; it comes back if the viewer goes back before
  the credits. The last episode of a series has no card.
- iPhone/iPad: the card is a button. Apple TV: the card is not focusable; a click on the picture starts the next
  episode while it shows, the Play/Pause key still pauses, Menu dismisses it first. The player's focus model is
  left as it is.

- Reaching the credits saves the episode as finished (position = duration): with 2 or 3 minutes of credits an
  episode stayed under the 90 % threshold, kept its progress bar and never moved « Reprendre » on. Going back
  before the credits saves the real position again.
- The opening titles get a « Passer le générique » pill: a chapter named « Opening », « OP », « Intro » or
  « Générique (de début) » in the first half, up to the next chapter, at most 4 minutes. A tap (a click on the
  picture on Apple TV) jumps to its end; it is never skipped on its own. Without such a chapter nothing shows.

## Consequences

- Without credits chapters, the card cuts a scene placed in the last minute after a 10-second warning; × or Menu
  keeps it.
- Files whose chapter names are unusual fall back to the last minute.
