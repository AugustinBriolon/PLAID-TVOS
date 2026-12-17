# 64. Two choices over the credits, and autoplay only when the credits are known

Date: 2026-11-27

## Status

Accepted. The controls staying up while a button has the focus is replaced by
[ADR 0099](0099-resume-lands-on-the-title-and-never-loses-it.md). Amends ADR 0054 (when the card shows, how it fills, how the Apple TV reaches it).

## Context

Tester feedback on the countdown of ADR 0054:

- It sometimes came too early. Without a credits chapter it showed 60 s before the end and started the next episode
  10 s later, cutting the last 50 s of the episode, which is often story. A chapter named « Post-credits » also read
  as the credits.
- Clicking it, or letting it fill, dropped the viewer on the episode list on the Apple TV. `playNextEpisode` closed the
  session before looking up the next sources, and the player cover is bound to the session.
- On the Apple TV the only way to keep watching was Menu, which nothing on screen told. The tester asked for the
  usual pair: « Regarder le générique » and a filling « Épisode suivant ». They also asked for fixed « Recommencer »
  and « Épisode suivant » buttons.

## Decision

- `UpNext.plan` decides when the card shows and whether it may start the next episode early:
  - **Credits known to run to the end.** The last credits chapter in the second half has nothing after it except a
    preview (« Preview », « Next episode », « Yokoku », « Prochain épisode »…). The card shows at that chapter and
    fills over 10 s of watched time, as before.
  - **Otherwise it is a guess.** This covers no chapters, or a scene after the credits (« Post-credits », « Stinger »,
    « Épilogue »…, which are never taken for credits). The card shows 30 s before the end and fills over the last
    10 s of the file only. The next episode never starts before this one is over.
- The card holds two buttons on both players: « Regarder le générique » (dismisses it, the credits play on) and
  « Épisode suivant » (red fill = countdown).
- On the Apple TV they are focusable. When the card appears, the focus moves to « Épisode suivant », but only if the
  focus was on the picture or on the fixed « Épisode suivant » button that the card replaces. Click starts the next
  episode, left reaches « Regarder le générique », and Menu does the same as that button. A click on the picture no
  longer starts the next episode.
- The controls get « Recommencer » (back to 0:00) and « Épisode suivant » (when there is one, hidden while the card
  shows). On the Apple TV, down from the picture reaches « Recommencer » when there are no track buttons.
- The next episode loads inside the open player (`play(…, keepsPlayer: true)`). Its loader stays on screen, and only
  a failure closes the player with its message.
- Saving the episode as seen is unchanged: the credits chapter, or 60 s before the end.

## Consequences

- Files without credits chapters play to the end before the next episode starts. A viewer who wants it sooner presses
  « Épisode suivant » on the card or in the controls.
- A chapter list with an unknown name after the credits is treated as a guess (safe side).
- Watching the credits then reaching the end still starts the next episode, as at the end of any episode.
