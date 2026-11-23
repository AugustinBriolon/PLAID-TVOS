# 41. A resume uses the same source and tracks as last time

Date: 2026-11-23

## Status

Accepted.

## Context

- A viewer watched a film in its original language with French subtitles, came back the next day and had no
  subtitles; the "Sous-titres" button was on screen but could not take focus.
- Each play ranked the extension's streams again and took the three best of the moment: another release than the
  one watched the day before can lack its subtitles or its audio.
- Each play also applied the general track preferences again: a track picked by hand in the player was forgotten.
- A button that opens nothing was shown disabled, which the focus engine skips.

## Decision

- A profile's last choice for each title stays on the device (`PlaybackChoice`, `StorageKey.playbackChoices`): the
  source that really started, and the audio and subtitle picked in the player, as the short titles shown there
  (« Français », « Anglais (VO) »), or "subtitles off".
- The source is remembered by its file name or labels (`StreamItem.sourceKey`), never by its link: links embed keys.
- On resume the remembered source goes first among the candidates when the extension still returns it, and the
  remembered tracks win over the general preferences when the file has them; otherwise the usual rules apply.
- libVLC can announce subtitle tracks after the audio ones: the default choice is made again while the film has
  barely started (under 5 s played) if the track list grew and the viewer changed nothing.
- The Audio and Sous-titres buttons are shown only when there is something to choose.

## Options considered

### Option A: remember per title, on the device (chosen)

- Pros: a resume looks like the day before; no server change; nothing secret stored.
- Cons: not shared between screens; a release renamed by the extension is not recognised.

### Option B: sync the choice with the account

- Pros: the same choice on every screen.
- Cons: sources differ per device (codec, resolution), so the remembered source would often be wrong elsewhere.

### Option C: only fix the button

- Pros: smallest change.
- Cons: the subtitles still vanish on resume.

## Consequences

### Positive

- Resuming a title brings back its source, its audio and its subtitles when they still exist.

### Negative

- Up to 300 titles are remembered per profile; older ones fall back to the general preferences.

### Neutral

- Deleting a profile deletes its choices. Downloads keep their own track preferences.

## References

- [ADR 0033](0033-subtitle-appearance.md), [ADR 0037](0037-downloads-for-allowed-extensions.md)
