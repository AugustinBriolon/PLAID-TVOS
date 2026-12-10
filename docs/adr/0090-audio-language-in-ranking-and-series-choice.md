# 90. Sources rank by audio language; a series resumes with its last episode's choice

Date: 2026-12-10

## Status

Accepted. Extends ADR 0041 (resume with the same source and tracks) and ADR 0054 (opening skip pill).

## Context

- A French-speaking profile resumed an episode and got a Turkish and English release. `StreamRanker` ordered
  sources by playability, codec, cam/3D, cached and quality only: the preferred audio language
  (`AppPreferences.preferredAudioLanguage`) was used only to choose a track inside the file once it played, too late
  when the file has no French track.
- ADR 0041 remembers the source and tracks per video id. For a series that is per episode: resuming another episode
  from the title page found no choice, and the release group was kept only by « Épisode suivant » inside the player.
- On a series page, « Plus » offered no source picker (films only); changing the language of the episode to resume
  needed a long press on its card.
- libVLC draws subtitles inside the picture at a margin fixed when the library starts (`--sub-margin`); VLCKit's
  runtime text renderer API sets only font, size and colour. With the controls up, the lines sat under the timeline.
- tvOS opens the rail when a move to the left fails. After a cover or a menu closes, the page can briefly hold no
  focus: any move then fails, and the rail opened instead of the page getting its focus back.

## Decision

- **Language in the ranking.** A component after playable / decodable / not-cam and before cached and quality:
  0 the release names the preferred language (or a French dub tag VFF/VFQ/VF for French), 1 it names no language,
  2 it names only others. Untagged releases sit in the middle: they are often the original version, sometimes a
  multi-audio file. The same order feeds « Lecture », the title page's availability check and the source picker.
- **Series-level choice.** Every choice saved for an episode is also saved under the series id, without the source
  key (another episode is another file), plus the source's `bingeGroup` (new optional field of `PlaybackChoice`,
  decoded as nil from older data: nothing is migrated or lost). A resume looks up the episode's own source first,
  else prefers the series' release group; tracks are the episode's own choice, its gaps filled from the series'.
- **« Choisir une source » in « Plus » for a series**, applied to the episode « Lecture » would play.
- **Subtitles above the controls.** While the controls are up and a subtitle track is on, the picture scales to the
  area above the controls band (anchored at the top) so libVLC's lines land above the timeline.
- **The skip pill shows the focus ring** of the credits buttons while the picture holds the focus, since a click
  then skips (ADR 0054 keeps it not focusable).
- **Lost focus is not a request for the rail.** A failed move with no previously focused item resets the focus into
  the page; the after-playback restore retries from 120 ms like the other restores.

## Options considered

- A hard filter on language: rejected, a title with no French release would show nothing.
- Raising `--sub-margin` for good: subtitles would sit high even with the controls hidden.
- Rendering subtitles ourselves: right long-term (also for styling), too large for this fix.
- Calling libVLC's private vout variables for a runtime margin: not public API (App Review 2.5.1).

## Consequences

- An English-only 4K release now loses to a French 1080p one for a French profile; cached still beats uncached
  within the same language rank.
- The series-level entry counts in `LibraryStore.maxPlaybackChoices` like any other.
- The picture shrinks (about 16 %) while the controls show with subtitles on; the timeline no longer hides lines.
