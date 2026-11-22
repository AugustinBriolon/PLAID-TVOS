# 33. Subtitle appearance: two choices in Réglages

Date: 2026-11-22

## Status

Accepted.

## Context

- libVLC draws text subtitles at 1/16 of the picture height, which the owner found too large on a television.
- The owner wants a default suited to each screen and two adjustable things only: the size and a background.
- VLCKit 3 takes these renderer settings as options of a libVLC instance, not of a media or a running player.

## Decision

- **In Réglages → Lecture & audio, not in the player.** It is chosen once; the player's panel stays for choosing a
  track. It also matches the engine: a change applies to the next playback.
- **Two preferences**, kept on the device (`AppPreferences`): size (Petite, Moyenne by default, Grande) and a dark
  band (off by default).
- **Size is relative to the picture and starts from the kind of screen** (`SubtitleStyle.lineDivisor`):

  | Screen | Petite | Moyenne | Grande |
  |---|---|---|---|
  | Television | 1/28 | 1/24 | 1/20 |
  | iPad | 1/26 | 1/22 | 1/18 |
  | iPhone | 1/24 | 1/20 | 1/16 |

- **One libVLC instance per style**, shared by the players (`VLCPlayerEngine.library`). An instance created with
  options loses VLCKit's defaults, so they are repeated.
- **A preview at real size** under the two rows (`SubtitlePreview`).

## Consequences

### Positive

- One choice looks the same at 1080p and 4K. Checked on an Apple TV HD in default and large-with-band styles.

### Negative

- Image subtitles (PGS, VobSub) keep the size and look of the file.
- A change is not visible in the playback already running.
- On an iPhone held upright the picture, and so the text, is smaller than the preview, which shows landscape.
- The list of VLCKit defaults must be checked when the kit is updated.
