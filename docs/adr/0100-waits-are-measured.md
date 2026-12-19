# 100. Each feature's wait is measured, and the app does not ask twice for what it just learnt

Date: 2026-12-19

## Status

Accepted.

## Context

The owner asked for every feature to answer 100 times faster, with measured numbers. Nothing measured the waits: only
libVLC's start-up probe and one calendar test existed.

## Decision

1. **A measuring tour in the app** (`Sources/Services/PerfTour.swift`, Debug builds, `PLAID_DEBUG_PERF=1`) times the
   wait behind each feature at the level both apps share (view models and services), and
   `scripts/perf/measure.sh <simulator> [runs]` launches it, with a local extension that answers after 300 ms
   (`scripts/perf/extension.py`). « cold » is the first time after the HTTP cache was emptied, « again » the same
   thing asked a second time. `measure.sh compare` prints the before/after table.
2. **The title page asks for its parts together.** The seasons, the IMDb episode list and the platforms were asked one
   after the other; the page waits for the slowest instead of their sum.
3. **« Lecture » uses the lookup the title page just made** (`RecentLookups`, 90 s, used once so « Réessayer » always
   asks again; an answer without a source is not kept), and a title's IMDb id is asked once per launch.
4. **An answer TMDB gave less than 10 minutes ago is used again** (`TMDBService.answerFreshness`). TMDB sends some
   home lists with `max-age=0` while the others may be kept for hours: every page waited about 100 ms for them.
5. **The awards rows are built once per launch**: walking every ceremony took more than half of a home page's time.
6. **Search waits 250 ms after the last key** instead of 400 ms.
7. **The home of the last launch shows first** (`HomeSnapshotStore`, the app's caches, less than a day old, same
   rows and language), and the catalogs' answer replaces it. The owner allowed it on 2026-12-19, knowing that lists
   up to a day old show for a moment. Measured on the iPhone simulator, 5 launches: a home ready in 7 ms (worst
   115 ms) at the next launch, against 252 ms before. With no network the saved page stays instead of an error.

## Measures

Medians and worst of 5 launches each, Debug builds, on the development Mac's network (TMDB's CDN answers in 15 ms
there: a home connection is slower, and the network part of each line grows with it). The « source lookup » lines
include the extension's own 300 ms.

iPhone app (simulator iPhone 18 Pro, iOS 27.2):

| Feature | Before: median / worst (ms) | After: median / worst (ms) | Ratio |
|---|---|---|---|
| home, one list cold | 18 / 86 | 103 / 286 | 0.2x |
| home, top 10 cold | 13 / 106 | 11 / 100 | 1.2x |
| home cold | 252 / 253 | 115 / 116 | 2.2x |
| films tab cold | 148 / 158 | 120 / 122 | 1.2x |
| series tab cold | 207 / 215 | 34 / 38 | 6.1x |
| film page cold | 41 / 120 | 49 / 68 | 0.8x |
| series page cold | 160 / 494 | 65 / 73 | 2.5x |
| search results cold | 424 / 455 | 274 / 302 | 1.5x |
| person page cold | 18 / 21 | 16 / 20 | 1.1x |
| saga page cold | 28 / 30 | 26 / 29 | 1.1x |
| release calendar cold | 31 / 33 | 31 / 43 | 1.0x |
| source lookup, film cold | 340 / 357 | 334 / 420 | 1.0x |
| resume a series cold | 318 / 322 | 310 / 316 | 1.0x |
| home, one list again | 1 / 1 | 2 / 2 | 0.5x |
| home, top 10 again | 1 / 1 | 1 / 1 | 1.0x |
| home again | 238 / 245 | 11 / 16 | 21.6x |
| films tab again | 153 / 162 | 11 / 15 | 13.9x |
| series tab again | 213 / 223 | 11 / 14 | 19.4x |
| film page again | 8 / 9 | 10 / 14 | 0.8x |
| series page again | 8 / 8 | 8 / 9 | 1.0x |
| search results again | 410 / 413 | 256 / 259 | 1.6x |
| person page again | 2 / 2 | 2 / 4 | 1.0x |
| saga page again | 8 / 8 | 8 / 10 | 1.0x |
| release calendar again | 4 / 4 | 4 / 5 | 1.0x |
| source lookup, film again | 314 / 318 | 0 / 0 | 3140.0x |
| resume a series again | 323 / 328 | 4 / 6 | 80.8x |
| playback start (local file) | 490 / 570 | 590 / 600 | 0.8x |

Apple TV app (simulator Apple TV 4K, tvOS 27.2):

| Feature | Before: median / worst (ms) | After: median / worst (ms) | Ratio |
|---|---|---|---|
| home, one list cold | 15 / 22 | 74 / 863 | 0.2x |
| home, top 10 cold | 13 / 15 | 14 / 102 | 0.9x |
| home cold | 240 / 248 | 118 / 578 | 2.0x |
| films tab cold | 70 / 96 | 34 / 129 | 2.1x |
| series tab cold | 206 / 248 | 39 / 467 | 5.3x |
| film page cold | 40 / 43 | 58 / 59 | 0.7x |
| series page cold | 163 / 290 | 86 / 220 | 1.9x |
| search results cold | 421 / 434 | 273 / 288 | 1.5x |
| person page cold | 18 / 26 | 19 / 33 | 0.9x |
| saga page cold | 28 / 33 | 33 / 115 | 0.8x |
| release calendar cold | 31 / 38 | 37 / 39 | 0.8x |
| source lookup, film cold | 338 / 366 | 353 / 425 | 1.0x |
| resume a series cold | 318 / 349 | 322 / 325 | 1.0x |
| home, one list again | 1 / 1 | 2 / 2 | 0.5x |
| home, top 10 again | 1 / 1 | 1 / 1 | 1.0x |
| home again | 232 / 239 | 13 / 18 | 17.8x |
| films tab again | 48 / 52 | 11 / 12 | 4.4x |
| series tab again | 193 / 199 | 11 / 13 | 17.5x |
| film page again | 8 / 9 | 9 / 11 | 0.9x |
| series page again | 8 / 12 | 8 / 11 | 1.0x |
| search results again | 408 / 408 | 257 / 262 | 1.6x |
| person page again | 2 / 2 | 2 / 9 | 1.0x |
| saga page again | 8 / 8 | 10 / 14 | 0.8x |
| release calendar again | 4 / 4 | 6 / 9 | 0.7x |
| source lookup, film again | 312 / 315 | 0 / 0 | 3120.0x |
| resume a series again | 317 / 322 | 5 / 9 | 63.4x |

The first request of a « cold » pass (« home, one list cold ») reads slower after. The likely reason, not verified:
the app now asks TMDB less while its first page loads, so that request also opens the connection. The pages
themselves are not slower.

## What stays, and why 100x is out of reach there

- **A first load from the network** (the Films and Séries tabs' first visit after a day, pages, search, a first
  source lookup): the time left is the round trip to TMDB or to the extension.
- **A source lookup** waits for the slowest extension (300 ms here by construction, up to 15 s for a real one).
- **Playback start**: 0.5 s for a local file, the same with libVLC's file buffer at 300 or 100 ms. A network stream
  waits for libVLC's 4 s buffer to fill; that value is traded against stalls and needs a real connection to change.
- **Pairing and « Lire sur… » between screens** wait for polls every 2.5 s and 10 s: polling more often costs Worker
  requests (ADR 0063).
- **Chromecast start**: the TV's own receiver takes 2 to 13 s to open; not measured by this script
  (`scripts/cast-sim/check.sh` times it).
- Not measured here: downloads, profiles, sign-in, Picture in Picture, Top Shelf, the reduced player, the hub and
  « Pourrait vous plaire » rows, the launch sync.

## Consequences

- A title page or a list opened again within 10 minutes may show TMDB's answer of up to 10 minutes ago.
- Rerun `scripts/perf/measure.sh` before and after any change that claims to be faster.

## AirPlay video start (2026-12-19)

The owner's report of an AirPlay start to a Samsung The Frame: 7.7 s from the TV picked to its picture. 1.5 s read
the film's index, 1.9 s made the first segment before the TV was told, 0.7 s was AirPlay handing over, 3.6 s was the
TV loading its first two segments.

- The film's index is read while the film plays on the phone (`MatroskaIndexLoader.prefetch`) and kept for the last
  three films, so a TV picked later, or a Chromecast, starts without it.
- AirPlay video handed the TV its whole-film stream as soon as the conversion ran (`waitsForFirstSegment: false`):
  4.1 s to the picture on the Frame instead of 7.7 s, but the owner heard the sound out of step. The sound's shift is
  read from the audio session's latency as the conversion starts, and the TV taking the stream meanwhile changes it.
  Reverted the same day: AirPlay video waits for its first segment again; the index read ahead stays.

Measured with `scripts/perf/airplay.sh` (the simulator's own player stands for the TV, the film 150 ms away through
`scripts/perf/remote-film.py`, sent 5 s after it plays), 5 runs each: median 1361 ms, worst 6631 ms before; median
1073 ms, worst 1421 ms after. Not measured on the Frame. What stays is the TV's own loading (3.6 s in the report) and
AirPlay's hand-over (0.7 s), which the app does not control: 100 times faster is out of reach there.

## The player's open and close (2026-12-19)

The owner's recording of « Reprendre la lecture »: the title page was pushed at the tap, faded in over the card, and
the player grew a second and a half later out of a card no longer on screen. Counted per drawn frame with
`PLAID_DEBUG_MOTION=1` and `scripts/perf/motion.py`, on a real card in the iPhone 18 Pro simulator
(`PLAID_DEBUG_ANY_SOURCE=documents:<file>` makes every title play a local file and pass the title page's source check).

| | before | after |
|---|---|---|
| Player shown after the tap | ~1.5 s, over the title page | at once, out of the card |
| Bounces past the whole screen (corners and clip toggling) | 1 per opening, 3–4 frames outside | 0 |
| Longest frame during the opening's motion | 73–180 ms | 33 ms |
| Longest frame during the closing's motion | 54–183 ms | 33–42 ms |
| « Lecture en cours » bar left on screen after a close | 0.8 s, then removed | none |

What moved, each measured: the title page opens under the player once it covers the screen, without animation, and
closes back into the card (`openUnderPlayer`); the spring has no bounce; completions wait for the last frame
(`.removed`); libVLC starts the film once the player stands still (its picture setup holds the main thread 600 ms),
at most the opening's 0.42 s later; the X pauses the film and libVLC stops once the player is off the screen; the bar
leaves the tab bar while the player still covers the screen; a leaving player lets touches through to the page.

Left: 70–110 ms between the tap and the first moving frame, at both ends, where the frame stands still (no jump). The
simulator's frame pacing is not the device's: not measured on an iPhone.

Amended the same day: a page zooms out of its source only when the source is on screen (`ZoomFromSource`). Pages
opened from code (a menu, a reminder, « Voir tout », the player) had a source id with no view behind it; iOS then shrank
the page under them into a rounded card, a dark band behind the Dynamic Island (owner's recording). They slide in now,
and the title page under the player no longer closes into the resume card, whose picture emptied during the zoom. The
film's start waits up to 4 s, not 1 s, for the opening to end: just after launch the opening took longer, and the film
started mid-way froze the half-open player. Multi-second stalls seen in the simulator that afternoon came with
`kernel_task` at 262 % CPU (the Mac throttling), not from the app: its main thread was idle in a Time Profiler trace.

Amended again that evening, after the owner's recording of that build: the band behind the Dynamic Island still stood
on the page under the player, then turned black at the last frame; and the card's picture faded out over a black
player. Cause of the first: the player was laid out in the safe area and its black background went past it by itself
(`ignoresSafeArea`), which a view does only while it touches the safe area's edge, so only once the player was whole.
`ExpandingPlayer` now lays the player out once, in its final place, and only draws it smaller and elsewhere (clip,
scale, offset), over a black the size of the screen: the black reaches under the island from the first frame to the
last, with no layout per frame. The second: no picture fades any more. The player shows the card's picture, 16:9
where the film's comes (`MobilePlayerHost.poster`), so the scaled player draws it exactly over the card at the start;
it stays until the film plays, and the film fades in over it (0.25 s). The slide off the screen does not fade either.
The film's view is kept at 1 % opacity under the picture, not hidden: libVLC did not start a film in a hidden view.
Simulator, Mac under load: opening 43 frames, longest 33 ms, no reversal, no frame outside; close longest 67 ms.
