# 74. Player buttons hand the focus back, « Recommencer » can be undone, « Épisode suivant » names the episode

Date: 2026-12-06

## Status

Accepted. Amends [ADR 0064](0064-credits-choices-and-safe-autoplay.md) (fixed « Recommencer » and « Épisode suivant »
buttons on the Apple TV).

## Context

The owner reported that the Apple TV player's « Recommencer » and « Épisode suivant » buttons still misbehaved. Reproduced
on the tvOS simulator with a local test file and timestamped focus traces:

- After « Recommencer », the focus stayed on the button and the controls never hid: the idle timer only hides them when
  the picture has the focus. The next click, the reflex « pause », restarted the episode again. « Épisode suivant » in the
  controls kept the focus the same way.
- A swipe down from the picture let the focus engine pick the nearest button, « Recommencer » on the right. The code then
  moved the focus to « Audio » in a task that ran up to a second late while libVLC buffered. A click in between
  restarted the episode by mistake, and the late task could send the focus away from where the viewer had moved it.
- Showing the controls with a click on the picture sometimes left the focus on nothing; the next swipe went nowhere.
- « Recommencer » did nothing on a source that cannot seek (`guard player.isSeekable`).
- « Épisode suivant » did not say which episode, and was offered for one not aired yet, whose sources do not exist.

## Decision

- A button that acts hands the focus back: « Épisode suivant » to the picture, « Recommencer » to « Revenir à 23:14 ».
  The controls keep the rule of ADR 0064: they stay up while a button has the focus, so a viewer reading them is never
  cut off.
- « Recommencer » keeps the place it left for 8 seconds of playback (not offered before 10 s). « Revenir à … » sits
  where the credits choices sit, takes the focus, so a second click by mistake only undoes the first. Menu dismisses it.
- A source that cannot seek is opened again at the position (`PlayerController.move(to:)`), for both actions.
- Down from the picture lands on the first control (`defaultFocus` with `.userInitiated` priority): « Épisode suivant »
  when there is one, now placed first, then Audio, Sous-titres, Recommencer. A programmatic focus move reads the focus
  when it is asked for, not when its task runs, and gives up if the viewer has moved meanwhile. It retries a few times,
  as the engine sometimes refuses a request while it settles. A focus left on nothing goes back to the picture.
- « Épisode suivant » reads « Épisode suivant · S2:É5 » (VoiceOver: season, episode and title), in the controls and on
  the credits card. An episode with a release date after today is not « next » (`VideoItem.hasAired`); no date counts as
  aired.

## Consequences

- The fixed buttons can no longer repeat an action on a second click, and the remote is no longer left driving nothing.
- On the simulator the focus engine still occasionally refuses the move to the buttons for about a second right after a
  scrub; the retries cover most of it, the next swipe down always works. Not yet checked on a physical Apple TV.
- The iPhone player shares `PlayerController` (undo, reload on a source that cannot seek) but shows no « Revenir à … »
  yet.
