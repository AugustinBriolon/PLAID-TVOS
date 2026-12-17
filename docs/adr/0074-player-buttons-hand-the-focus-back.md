# 74. Player buttons hand the focus back, « Recommencer » can be undone, « Épisode suivant » names the episode

Date: 2026-12-06

## Status

Accepted. The controls staying up while a button has the focus is replaced by
[ADR 0099](0099-resume-lands-on-the-title-and-never-loses-it.md). Amends [ADR 0064](0064-credits-choices-and-safe-autoplay.md) (fixed « Recommencer » and « Épisode suivant »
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

- During a scrub the controls are dimmed (opacity 0.25), never invisible: at opacity 0 tvOS dropped the buttons from
  the focus engine and did not take them back, and down right after a scrub stayed on the picture every time.
- The iPhone player shows « Revenir à … » too and names the next episode.
- `PlayerButtonsTests` (UI-test bundle, `XCUIRemote`) replays the flows on a local three-episode test series
  (`-plaidDebugPlayEpisodes`, Debug builds; `PLAID_DEBUG_PLAY_EPISODES` on iPhone) and prints a pass rate per check.

## Consequences

- The fixed buttons can no longer repeat an action on a second click, and down always reaches them.
- Measured on the tvOS simulator with remote events: down lands on « Épisode suivant » 8/8, down after a scrub 8/8,
  restart then undo 4/4, next episode then none for an unaired one, credits card autoplay and « Regarder le générique ».
  Not yet run on a physical Apple TV.

## Amendment 2026-12-06: button order

The Apple TV row now reads « Recommencer » on the left and « Épisode suivant » on the right, as on the iPhone. Down from
the picture still lands on « Épisode suivant » (`firstControl`), so the safe button keeps the focus whatever its place;
`PlayerButtonsTests` reaches « Recommencer » with a left swipe and measured 8/8, 8/8, 4/4, 1/1 and 1/1 after the swap.
