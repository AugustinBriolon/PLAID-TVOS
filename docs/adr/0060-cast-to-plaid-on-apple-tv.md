# 60. « Lire sur… »: Plaid on an Apple TV, or a Chromecast through libVLC

Date: 2026-11-26

## Status

Accepted.

## Context

- The owner wants to send what plays on the iPhone or iPad to a TV: an Apple TV, a Chromecast or another device.
- The raw material settles it: `stream-formats.tsv` (the household's extensions, 39 files over 20 titles, measured
  2026-11-15) is 100 % Matroska. AirPlay video (AVPlayer on the receiver) and the Chromecast Default Media
  Receiver play MP4, MOV, HLS or WebM: **0 of 20 titles** would play. Plaid's own Apple TV app plays all 20, since
  it embeds the same libVLC player as the phone.
- A custom Cast receiver would be a web page on the Chromecast: Media Source Extensions do not take Matroska
  either. Remuxing or transcoding needs media hosting the owner does not pay for (ADR 0051).

## Decision

- « Lire sur… » in the iPhone/iPad player lists the account's screens whose Plaid can receive and hands over a `CastRequest`: the title, the episode, the exact source,
  the position and the audio and subtitle choices.
- The Worker keeps it in `cast_requests` (migration 0011): one pending request per screen, the newest wins,
  dropped after 2 minutes so a TV opened later never starts a film by surprise, handed over once.
- The Apple TV app asks `GET /api/cast/next` every 5 seconds while it is open (tvOS apps do not run in the
  background), then plays that source 5 seconds before the phone's position, with its tracks. The phone follows
  `GET /api/cast/status` for up to 2 minutes and closes its player once the TV has picked the request up (since ADR 0084: once the TV says playback started).
- Amended the same day: « can receive » is `sessions.cast_seen_at_ms` (migration 0012), written by
  `/api/cast/next` at most every 20 seconds. `last_seen_at_ms` said nothing about it: the first test sent the film
  to an Apple TV whose older Plaid never asks. A screen asked less than 45 seconds ago is « open » and starts
  within seconds; otherwise the row reads « Plaid fermé » and the phone says to open Plaid there (tvOS offers no
  way to launch an app on another device): the request starts when it opens.
- Chromecast (amended the same day, owner's request): libVLC's own Chromecast output, already in MobileVLCKit
  (`stream_out_chromecast`, discovery by `bonjour_renderer`), takes over the phone's player: it remuxes the Matroska
  file and converts unsupported audio on the phone while it streams over the Wi-Fi. The file reopens at the same
  second on the Chromecast; the phone keeps the controls. iOS asks for local network access
  (`NSLocalNetworkUsageDescription`, `NSBonjourServices: _googlecast._tcp`).
- AirPlay, for any Apple TV with or without Plaid (owner's request): libVLC has no AirPlay video output, so the
  route is iOS screen mirroring, started from the Control Center (no public API starts it). The app declares an
  external display scene (`UIWindowSceneSessionRoleExternalDisplayNonInteractive`, through
  `PlaidMobileAppDelegate`): while a video plays, its view moves full screen onto the TV, as VLC does, and the
  phone keeps the controls; otherwise the TV mirrors the phone. The Matroska file is decoded on the phone, so
  every source plays.
- The player tells iOS what plays (audio session `.playback` / `.moviePlayback` / `.longFormVideo`, Now Playing
  info, remote commands) and keeps the sound in the background (`UIBackgroundModes: audio`): the lock screen and
  Control Center show Plaid with its AirPlay button. The player's bar has the system AirPlay button too (not a row
  of the « Lire sur… » sheet: a system menu over a sheet is a modal on a modal, which the HIG advises against); audio
  and subtitles share one menu, as in Apple's player, so the bar keeps three buttons. Picking an Apple TV sends the
  sound only (libVLC is not AVPlayer); the player then says so and points to screen mirroring for the picture. In the background the video track is turned off (iOS kills an app drawing on the GPU there)
  unless it is on the AirPlay screen.

- Amended 2026-12-03 (owner: no picture after coming back to the app, then a cut in the sound, then a slow picture):
  the video track now stays on for the first 3 minutes in the background. libVLC's video output stops drawing by
  itself while the app is not active and its VideoToolbox decoder restarts its session, so nothing reaches the GPU.
  Measured on an iPhone 16 Pro with a 10 s key-frame interval: picture back in 0.13 to 0.24 s and the sound untouched,
  against 2.4 s (up to 10 s) for a track turned back on, which waits for the next key frame. After 3 minutes the
  track is turned off, so a film left playing in a pocket does not decode pictures for hours; coming back then
  seeks to the current position (picture in 0.3 s, the sound cuts for an instant).

- Amended 2026-11-27 (a tester's cast stayed on the TV's Cast screen, nothing on the phone): libVLC's log exists
  only in Debug builds, so a failed Chromecast left no trace. While a cast runs, the engine adds a logger to its
  libVLC instance; `CastDiagnostics` keeps the last 1 500 lines from the cast chain (Chromecast output, conversion,
  local HTTP server, muxers) plus every warning and error, and Plaid's own notes (device, video flag, phase). Every
  URL is cut to `scheme://host:port` before it is stored, since a source URL may embed the debrid key. Settings ›
  Lecture › « Exporter le diagnostic du cast » writes it to a file only when the share sheet asks. Kept in memory:
  a tester exports right after the failed try, without closing Plaid.
- Amended 2026-11-28 (owner's request: read diagnostics without asking testers for files): when a cast ends (back
  on the phone, another device, player closed), the iPhone sends that cast's last 300 lines to `POST /api/reports`
  as kind `cast`; the admin lists them under « Casts ». Abuse guards, since anyone can call the route: signed-in
  accounts only; body refused above 96 kB before it is parsed; 300 lines of 240 characters kept, control characters
  dropped; URLs cut to their host again on the server; 10 a day per account and 300 a day for all accounts (the cap
  alerts the owner once); never announced in the chat; rows older than 30 days deleted on each write. Declared as
  « Other diagnostic data » linked to the account (`docs/release/app-privacy.json`) and in the privacy policy.
- Amended 2026-11-29 (iPad watchdog kill, no `cast` report ever received): detaching the logger from libVLC
  while a cast stopped deadlocked the main thread, before the diagnostic could be sent. One logger is now attached at
  the first cast and never detached; `CastDiagnostics` drops libVLC lines outside a cast. « Lire sur… » also explains
  screen mirroring for TVs that only speak AirPlay (Samsung, LG).

- Amended 2026-11-30 (owner's request, after two days of tests): AirPlay video. When the player's sound goes to an
  AirPlay TV, the phone can send the picture too, in full quality, instead of mirroring: a hidden libVLC rewraps the
  Matroska file as fragmented MP4 (picture untouched, sound as 5.1 AAC), the phone cuts it into a whole-film HLS
  playlist from the file's keyframe index (a growing playlist showed as « live » from 0:00 and made a Samsung TV
  unstable), converts on demand the segment the TV asks for, and serves it with byte ranges; an Apple player hands it
  to the TV. Timing is rebuilt by the app: each conversion is anchored on a listed keyframe, the sound keeps libVLC's
  clock, and each H.264 picture is placed by its own display order (libVLC mistimes reordered frames). Measured on a
  2 h film: picture within 1 ms of the source, sound within 0.1 s. Yet both TVs (Apple TV HD, Samsung The Frame 2019)
  played the sound at least a second ahead, while every measurement said the stream was right. The cause, found by
  filming the TV with the Mac's camera and microphone: with the phone's sound session on an AirPlay route, iOS
  reports 2 s of output latency and libVLC moves the sound up to 1 s early to make up for it, even in a conversion
  that plays nothing; every earlier measurement ran with the sound on the phone's speaker. The conversion adds that
  delay back (`FragmentedMP4Reader` `soundDelay`); the owner then saw his film in sync on the Apple TV. The owner then
  checked 1080p and 4K films on the Samsung and both Apple TVs: in sync. Settings › Lecture › « Vidéo en AirPlay »,
  on by default (an earlier choice to turn it off is kept); off, the AirPlay button sends the sound alone. A 4K HEVC
  film stutters on the Apple TV HD, which has no HEVC decoder: not a network matter. HEVC pictures keep libVLC's presentation times (only
  H.264 display order is read). For an Apple TV, « Lire sur… » and Plaid there remains the best way to play a film.
- Amended 2026-12-04 (a tester heard the sound on his TV and saw no picture; no report existed): AirPlay video now
  sends the same `cast` diagnostic as a Chromecast. A session starts when the conversion starts and ends, with its
  reason, when the picture comes back to the phone, another film opens, a Chromecast takes over or the player
  closes. The engine notes each state of the Apple player with its error and the latest entry of its error log;
  the three failures that give the picture back while the sound stays on the TV are named (`AirPlayVideoFailure`):
  the conversion failed or gave no first segment in 20 s, the Apple player refused the stream, or the TV did not
  take the picture within 8 s. The conversion's own libVLC instance gets a logger at creation, warnings and errors
  only, so the muxer's debug lines do not push the useful ones out of the 300 a report keeps. A route to AirPlay
  with « Vidéo en AirPlay » off sends nothing: nothing fails there.
- Amended 2026-12-05 (same tester, two Philips Android TVs with Chromecast built in): only one TV showed in
  « Lire sur ». An unrenamed Philips announces its model number, and the finder dropped any device whose name it
  already had; devices are now told apart by name and icon address (it carries the TV's IP), and repeated names
  are numbered. The TV also showed the end of the source URL as the title: the player now gives libVLC the film's
  title and poster, which it sends in the LOAD message. Known limit, not fixed: libVLC 3 always announces its stream
  as `"streamType":"LIVE"` (checked in the MobileVLCKit binary), so the TV and Google Home show a live timeline
  with no seeking; pause and seeking work from Plaid's player on the phone. Lifting it means a patched libVLC, or
  the Google Cast SDK playing the whole-film HLS playlist AirPlay video already builds.
- Amended 2026-12-05 (owner: the live timeline breaks the experience): a Chromecast TV now gets the whole-film HLS
  playlist AirPlay video already builds, loaded as `"streamType":"BUFFERED"`, so the TV and Google Home show the
  film's length and can seek. Changing libVLC's `LIVE` to `BUFFERED` would not have been enough: its stream is
  converted as it goes and has no length. `ChromecastPlayback` speaks the Cast protocol itself (`CastMessage`: TLS
  on port 8009, protobuf frames, JSON payloads; launch of the Default Media Receiver, LOAD, PLAY, PAUSE, SEEK,
  STOP, heartbeat), with Network.framework: no SDK, no private API. Rejected: the Google Cast SDK (a closed
  binary to ship and update for what is a handful of messages) and a patched libVLC (a build of our own to maintain).
  - The TV's certificate is not checked: a Chromecast presents one signed by Google's device authority for a bare
    IP, and only the session's playlist address travels on that link. libVLC does the same.
  - The phone's media server now sends CORS headers and answers `OPTIONS`: a Chromecast plays HLS in a web player,
    which refuses another origin's files without them (Shaka: error 1002, seen before the fix).
  - libVLC still casts, as before and with its live timeline, when the whole-film stream cannot be used: the file
    lists no keyframes, the TV's address is unknown, the device is a speaker, or the TV refuses the stream before
    ever playing it (the cast report says why). It also casts the next film opened during a cast (next episode):
    a film needs its length from libVLC before it can be planned. A stream that fails after it played means the TV
    left: the film comes back to the phone.
  - Checked without a Chromecast (none on the owner's network): the app's own stream played in the Shaka player in
    Chromium (not live, 0–180 s seek range, a jump to 120 s decoded), and the sender ran in the simulator against a
    stand-in receiver that decodes its frames with its own code (`scripts/cast-debug/`). Not checked: a real
    receiver. Its answer is in every cast report (`Cast HLS: MEDIA_STATUS … streamType … duration … seek …`);
    open points are 5.1 AAC and HEVC on a given TV, and how long a TV waits for a segment converted on demand.
- Amended 2026-12-05 (what the first real report could not answer): a cast report now opens with the film's
  formats (codec and size of the picture, codec and channels of each sound track) and every cast device found,
  not only the one picked: a TV missing from « Lire sur » left no trace before. It notes the taps in the phone's
  player (what follows without one came from the TV or from Plaid), the app going to the background and the phone
  locking, and what the TV asks the phone's media server: who asks (its user agent), the first eight requests,
  then only a request answered 404 or after 2 s or more, and each conversion restarted for a segment.
  - Security: libVLC logs the film server's request lines (`GET /<addon key>/…`), which the URL redaction did not
    cut since they hold no scheme: reports from builds up to 202612041737 carried them. The app and the server now
    cut a request line to its method. The one report received before that (id 8) still holds its lines as sent
    until the owner has it redacted or it is purged at 30 days.
  - Less noise: libVLC's requests to the film's server keep the headers that matter and only the first twelve; a
    line that keeps coming back is kept twice then counted; warnings libVLC prints at every start are left out. A
    long cast keeps its first 40 lines and its last ones, and says how many were left out.
  - A report the server did not get is kept on the phone (the newest three, seven days) and sent at the next
    launch: a cast often ends because the network did.
  - The admin lists one account's reports from any of them (« Ses signalements »), without showing an address.
  - Not done: reports from a viewer who is not signed in. The route refuses them on purpose (abuse guard, and the
    data is declared as linked to the account); changing it is the owner's decision.
- Amended 2026-12-05 (first reports from build 202612051425: timeline still live, sound without picture on a
  Chromecast): the whole-film stream never ran on a real device. It took the TV's address from libVLC's icon URL,
  which libVLC's iOS discovery (`bonjour_renderer`) leaves empty, and fell back to libVLC without a word. The
  address now comes from the device's own `_googlecast._tcp` announcement (`NWBrowser`, already declared for local
  network access), matched to libVLC's name (`fn`, or `fn (md)`); no match, or two, keeps libVLC so the film never
  goes to the wrong TV, and the report says so. The link forbids proxies and gives up after 10 seconds: a link that
  neither opened nor failed left the film on « opening ». Reports now name each device's model. Proven with a fake
  Chromecast announced by `dns-sd` (`scripts/cast-debug`), not on a TV. Open: a 4K HEVC film on a first to third
  generation Chromecast, which cannot decode it; the next report tells whether the TV refuses the stream. A TV on
  Titan OS has neither Cast nor a protocol Plaid speaks: it does not appear in « Lire sur ».
- Amended 2026-12-05 (owner: stop the back-and-forth with testers; no Chromecast to test on): a simulated
  Chromecast, `scripts/cast-sim/` (replaces `scripts/cast-debug/`). It announces itself like a device (`dns-sd`,
  with a model), speaks CASTV2, and plays what is LOADed with Shaka (the Default Media Receiver's player) in Chrome
  for Testing, refusing what the simulated model cannot decode (profiles from Google's supported-media table:
  Chromecast 3rd gen, Ultra, Google TV; Android TV assumed like Google TV). A single-file load (libVLC) is probed
  with ffprobe for a picture. It judges picture (frames shown, not decoded), sound, timeline, pause, resume and
  seek. `check.sh <profile> <film>` drives the player's own cast path in the iOS simulator
  (`PLAID_DEBUG_PLAYER_CAST`). It found, and these builds fix:
  - The film's last segment never came (libVLC keeps the pipe open at the film's end until stopped): a 404 and
    an error instead of « finished »; a short film failed mid-way, the receiver fetching ahead. A segment name
    past the film crashed the app.
  - H.264 from Apple's encoder (display order counted one per frame, not two as x264 does) played twice too fast:
    picture frozen halfway, sound going on. The step is now read from the stream.
  - A TrueHD track went out silent: the iPhone's libVLC has no TrueHD decoder. Another track (same language
    first) is sent, and the report says so.
  - A TV that refuses the picture (HEVC 4K on a Chromecast up to 3rd gen) fell back to libVLC, which converts
    anything but H.264/VP8 with an encoder iOS lacks: sound only, the tester's report. Now the film comes back to
    the phone with a notice naming the device and the format; libVLC stays the fallback for H.264 only.
  - The phone locking stopped the stream (nothing plays on the phone during a Chromecast stream, so iOS suspends
    it): the player keeps the screen awake and says to keep Plaid open while casting.
  Not simulated: firmware quirks, Wi-Fi, the real receiver app's timeouts, and the Android TV codec list.
- Amended 2026-12-05 (owner: warn before the error, not after; filter sources by what the screen can play):
  - Each Chromecast's capability comes from its announced model (`md`), after Google's supported-media table
    (`CastDeviceProfile`): what it surely plays and the most it may play. « Chromecast » is both a 3rd generation
    (1080p H.264) and a Chromecast with Google TV (4K HEVC): 4K HEVC stays « selon le modèle » until a cast to that
    device plays it or the TV refuses it (`LOAD_FAILED`, or the TV's player in error before it ever played), which
    the phone keeps by the device's announced id (`CastDeviceMemory`, app defaults, no account data).
  - « Lire sur » checks the film playing (libVLC's tracks, else the source's name) against each TV before sending:
    a line per TV, with an icon as well as a color (compatible, selon le modèle, ne lit pas). Touching a TV that
    cannot show it asks first, in a modal sheet (`CastRefusalSheet`): what the source is, what that TV surely plays,
    then switch to the best-ranked source of the same film it surely plays, at the same second, and send
    (`PlayerController.switchSource`); try anyway; or cancel. Nothing is disabled. Not a confirmation dialog: it is
    an action sheet on iOS 18 and an arrow popover from iOS 26 (owner: no arrow). The sheet is opaque (over the
    moving picture), sized to its words, and at the largest text sizes its words scroll while the actions stay.
  - The iPhone source list filters on quality, sound (Atmos, 5.1 et plus, stéréo), French, and « Pour [TV] » among
    the TVs cast to before (no network discovery there, so no local-network prompt): sources that TV cannot show
    fold under « N sources que [TV] ne lit pas · Tout afficher ». The Apple TV keeps its quick filters.
  - Not covered: AirPlay (the system picks the device, which publishes no codecs) and the Android TV codec list
    (assumed like Google TV until a cast says). The switch to a compatible source is unit-tested and the question
    seen on screen, but the switch itself was not run end to end (the debug film has no other source).
- Amended 2026-12-07 (tester reports 8 to 10, cast-sim matrix):
  - Every reopen during a cast now keeps the source's own libVLC options (the headers some servers ask for): they
    were dropped, so such a source could neither cast nor come back to the phone.
  - A receiver answering `INVALID_REQUEST` or `ERROR` to a LOAD fails the stream at once, like `LOAD_FAILED`; it
    used to wait for the 30 s deadline. A connection in `waiting` (a Wi-Fi blip) keeps the 10 s connect deadline
    instead of failing at once. Without a Wi-Fi address the stream is not offered: the TV never gets `127.0.0.1`.
  - HEVC in the simulator: headless Chrome on a Mac decodes no HEVC (ffmpeg's own HEVC HLS shows no picture there
    either), so a HEVC profile cannot judge picture or sound; the verdict now says so. The rewrapped HEVC stream was
    checked with AVPlayer instead: 148 frames in 8 s, no stall, as ffmpeg's reference stream. The simulator's
    `play()` interrupted by the player's own buffering pause no longer counts as a TV error.
  - Still open: whether a real Chromecast with Google TV or the tester's Philips plays the 4K HEVC stream. The
    tester's next report from build 202612071226 answers it.
- Amended 2026-12-07 (tester reports 31 to 33, build 202612061918, « Sarah (Chromecast) », receiver user agent
  `X11; Linux armv7l … CrKey/1.56`): a 4K HEVC source got `LOAD_FAILED` (the film came back to the phone with the
  notice); then two 1080p H.264 sources played, and the TV's player stopped on an error 0.3 and 0.5 s after `PLAYING`,
  which the phone read as the TV leaving. Picture and segments were fine (found at once); the stream's sound was 5.1
  AAC, which a Chromecast up to the 3rd generation does not decode (Plex and Jellyfin cap AAC at 2 channels for
  Chromecasts). The receiver's error status was not logged; it now is.
  - `CastDeviceProfile.surroundSound`: 5.1 AAC for a Google TV Streamer and TVs with Cast built in, stereo AAC (192
    kb/s) for « Chromecast », Ultra and Nest Hub. Devices kept before get their model's sound (a TV that played 5.1
    keeps it; reading them all as stereo, as first written, downgraded every TV). An error within 5 s of
    `PLAYING` with 5.1 sound restarts the stream once in stereo at the same second, in the same report, and the
    device keeps stereo.
  - The receiver's user agent tells the one shared model name apart: Cast OS (`X11 … CrKey`) is a 1st to 3rd
    generation (1080p H.264 at most, stereo), Android a Chromecast with Google TV (4K HEVC, 5.1). Learned at the
    first cast, so « Lire sur » then says « ne lit pas » for 4K HEVC on that device.
  - Asked before sending (owner: find the best compatible source, say when there is none, never block): the question
    now also comes for a source the TV may not show when another source of the film surely plays
    (`CastDeviceProfile.asks`). Its buttons: switch to that source and send, « Envoyer quand même », « Fermer »; with
    no compatible source it says so and keeps « Envoyer quand même » and « Fermer ».
  - AirPlay video asks the same question when the sound goes to an AirPlay screen (route id, `airplay:<uid>`):
    H.264 up to 1080p surely plays on any AirPlay screen; HEVC and 4K are « peut-être » until an AirPlay video to that
    screen plays (or the Apple player refuses it, or the TV does not take the picture). « Fermer » leaves the sound on
    the TV and the picture on the phone. AirPlay screens then show in the source list's « Pour [TV] » filter too.
  - The user agent only widens a « Chromecast » from its model's guess: a later cast's lesson (stereo after an
    error, a refused format) is never undone by the next cast's user agent.
  - « Lire sur » picked while the film still opens (its length unknown) sent libVLC's live stream, no timeline nor
    seek (the simulator's fresh install, 2026-12-08): the cast now waits up to 8 s for the length, then sends the
    whole-film stream.
  - Simulator matrix 2026-12-08 (H.264 1080p + AC3): load, picture, sound, timeline, pause, resume, seek pass on
    chromecast-3 (stereo), google-tv, android-tv (5.1) and chromecast-ultra.
  - The simulator now reproduces the failure: a profile with `maxAudioChannels: 2` (chromecast-3, and stereo-tv, a
    model that says nothing of its sound) stops the player 0.5 s after it starts on a 5.1 stream, as the tester's
    did, and probes every stream (`ffprobe`, channels). stereo-tv proves the retry end to end (2026-12-08): 6-channel
    stream refused, stereo stream at the same second, every check passes; chromecast-3 gets 2 channels at once;
    android-tv keeps 6.
  - Evidence that would refute the sound hypothesis: the tester's reports 32-33 also show a conversion restarted at
    segment 0 and the TV asking segment 2 after segment 0. When stereo stops the same way the report now says « with
    stereo sound too: not the sound », so the next report decides between sound and timestamps.
  - Not checked on a device (no Chromecast, no Xcode here): stereo on the tester's Chromecast, and the question on
    an AirPlay route change. The tester's next report says whether the stereo stream plays.
- Subtitles on AirPlay video (amended 2026-12-08). AirPlay video carried no subtitles at all. The stream now announces
  the subtitle track chosen in the player: a master playlist (`master.m3u8`) names the film's playlist and a WebVTT
  playlist cut in minutes (`HLSSubtitles`), and `AirPlayVideoPlayback` turns the track on, since a player otherwise
  follows the viewer's caption settings.
  - Lines come from the film without downloading it: the Cues element, already read for the plan, lists where each
    line of a subtitle track is (cluster and position in it, as muxers write by default), and a minute of lines is a
    few ranged reads of 4 KB made when the TV asks for that minute (`AirPlaySubtitles`, `Matroska.subtitleCues`,
    `Matroska.subtitleBlock`). Text tracks only: SRT, and ASS/SSA without their styling; pictures (PGS, VobSub),
    compressed tracks and lines the Cues do not place are left out, and the report says so.
  - An extension's subtitle file (SRT or WebVTT) goes the same way, read once.
  - libVLC cannot do it: with `std{mux=avformat{mux=srt|webvtt|matroska}}` or `duplicate{select=spu}` it opens the
    subtitle tracks but never sends them to the stream output (four empty files, 2026-12-08), and it would have read
    the whole film for them.
  - Measured in the simulator (2026-12-08, test film with two SRT tracks): Apple's player reads the master playlist,
    turns « Français » on and shows the lines with their italics; the first picture is at 0.125 s, so lines are within
    about a tenth of a second.
  - Changing the subtitle track or turning it off sends the film again from where it is, like a sound change.
  - Only for films with a plan (the lines are on the film's clock); the subtitle delay setting does not apply on the TV.
  - Not checked yet: the Samsung 2023 web player and an Apple TV, and a real debrid film (count and speed of the
    ranged reads).
- A locked phone keeps the cast (amended 2026-12-14). A tester locked the phone by hand during a libVLC cast to a
  Philips 49PUS8503/12: the report shows `phone locked`, then the link to the TV dead 24 s later (reports 50 and 51).
  Keeping the screen awake does not cover a lock by hand.
  - During a Chromecast cast the phone now plays a silent loop on its own output (`CastKeepAlive`, `SilentSound`),
    from the cast's first phase to the player's stop: with the `audio` background mode already declared, iOS keeps
    the process running, so the conversion and the local server go on. The report says `keep-alive sound on`.
  - The video track is no longer turned off after 180 s in the background while casting (`NowPlaying`): during a
    libVLC cast that track is the TV's picture.
  - The report proves it or not by itself: a clock beats every second during a cast, off the main thread, and a beat
    more than 5 s late is written as `process frozen N s` (`CastDiagnostics.beat`). A cast that survives a lock shows
    lines after `phone locked` and no such line.
  - Rejected: a background task (about 30 s, then the same freeze); pausing the TV at the lock and starting again at
    the return (no review risk, but the film still stops).
  - App Review 2.5.4: the `audio` mode keeps a film playing, on a TV instead of the phone's speaker; the lock screen
    names it and holds its controls. Written in the review notes. The risk is a reviewer reading silent sound as a
    way to stay awake: if refused, fall back to the rejected pause-and-return.
  - Cost: the phone converts the film with its screen off, for as long as the cast lasts. If headphones are
    connected, the silent loop goes to them.
  - Checked: unit tests, and `scripts/cast-sim/check.sh android-tv` (seven checks pass, the line is in the report).
    Not checked: a real iPhone locked during a cast (the simulator never freezes an app), and the battery cost.
- Subtitles on a Chromecast (amended 2026-12-14, owner's go past the feature freeze, ADR 0095). Measured first in the
  simulator with a film of two sound tracks (440 Hz and 880 Hz) and one SRT track, on what the TV is served: a sound
  change worked on both paths (440 Hz then 880 Hz), but neither path carried a subtitle track, and choosing one
  still reloaded the stream (libVLC then logged `errors with codec subt`, as in a tester's report).
  - The whole-film stream now announces the chosen track the way AirPlay video does: the master playlist and the
    WebVTT minutes read from the film's index (`AirPlaySubtitles`, passed by `ChromecastPlayback.subtitle`).
  - Google's receiver lists an HLS stream's subtitle tracks itself, under its own ids, and drops tracks a sender
    names in its LOAD (one project's measurement, conspect-studio/conspect#466; Google documents the track API, not
    this). So the phone reads the TV's `media.tracks` in its MEDIA_STATUS and turns the first TEXT one on with
    `EDIT_TRACKS_INFO` (`CastPayload.subtitleTrackToTurnOn`). A TV that lists none within 15 s of the LOAD leaves a
    line in the report.
  - Choosing another track or none sends the stream again from the same second, as a sound change does.
  - libVLC's cast (a TV that refuses the whole-film stream, such as the tester's Philips) still carries none:
    burning lines in needs an encoder the phone lacks. A choice there no longer touches the stream, and the panel
    says « Cette TV ne reçoit pas les sous-titres : elle lit le film en mode compatible. »
  - Text tracks only (SRT, ASS/SSA without styling); picture subtitles (PGS, VobSub) are not sent, and the report
    says so.
  - Checked in the simulator, whose receiver (`scripts/cast-sim`, Shaka as Google's) now lists the stream's text
    tracks under offset ids, obeys `EDIT_TRACKS_INFO` and logs the line on screen: « LIGNE 15 » at 28.1 s for a line
    timed 28–29 s, the right lines after a jump to 40 s, through pause and resume; eight checks pass.
  - Not checked: a real Chromecast's receiver (the ids and timing of its track list), styling, and long films
    (a minute of lines is read when the TV gets there).
  - A sound change on libVLC's cast switched the track under the running stream: the TV then failed to decode, or
    the cast ended on resume (three runs of three in the simulator; two of two passed with no track change). The
    cast now starts again from the same second with that track chosen when the film opens (`:audio-track-id`),
    off the TV first as before a first cast: casting again on the same output still made the TV fail to decode
    (two runs of three). Checked: four runs of four pass, through pause, resume and a jump to 40 s, and the TV
    hears the new track. The simulator no longer crashes when a STOP comes while it reads the film's status.
  - Debug switches: `PLAID_DEBUG_PLAYER_CAST_TRACKS` (`=audio` for the sound only), `PLAID_DEBUG_CAST_LIBVLC`,
    `PLAID_DEBUG_TRACK_SHEET_CAST`.
- A Chromecast always gets stereo AAC (amended 2026-12-17, the owner's casts to a Philips 49PUS8503/12, reports 52 to
  55: live timeline, a pause that ended the cast, nearly every source « ne lit pas »). One cause for the three: the
  whole-film stream had failed on that TV every time (`detailedErrorCode 100` or `LOAD_FAILED`), libVLC's live cast
  took over, and the phone blamed HEVC for the refusal.
  - Measured on that TV (receiver CrKey 1.56, Chrome 92), same silent film, one change at a time: stereo AAC plays;
    5.1 AAC, AC-3 and E-AC-3 in fMP4 fail. With stereo, H.264 and HEVC Main 10 play, up to 4K.
  - `surroundSound` and the retry in stereo are gone: no Cast device was ever seen playing the 5.1 stream. The cost
    is surround sound on a device that might take it.
  - What phones learned while sending 5.1 is wrong: Chromecasts start again from their model (`castDevices.stereo`;
    the old list is copied, not deleted). AirPlay screens keep theirs. TPM171E is known to play 4K HEVC.
  - Start: the TV takes 7 to 13 s to open its media receiver, 0.1 s when it is open. The phone now connects at the
    tap, while the film is prepared, and the next episode keeps the receiver open and goes as a whole film too.
  - That receiver reads segment 0 before any other, wherever the film starts (EXT-X-START and dates change nothing).
    Converting there on demand threw away what was ready at the start position: it now has a conversion of its own.
  - MP4 films have a plan too (`MP4Index`, from the `moov` box): they ended on « no keyframe index ».
  - Picture times, for AirPlay video as well. From Matroska, libVLC shows each HEVC keyframe 0.2 s early: the display
    order is now read from the pictures (`HEVCPictureOrder`), as for H.264. An MP4 film's own times are kept. Served
    picture against source, ten films (x264, x265, VideoToolbox; open and closed groups; MKV and MP4): within 1 ms
    mid-film, one frame at the very start; it was 0.13 to 0.5 s off in HEVC. Sound: at most 0.07 s late.
  - A TV that goes away during a pause gives the film back paused, at the same second.
  - « Lire sur » lists an account's Apple TVs only when one of that model is on this Wi-Fi (its `_airplay._tcp`
    announcement), as many as were found, the latest used first. An Apple TV with AirPlay turned off is not listed.
  - Checked on the real Philips with the app's own player (in the simulator, through a relay on the Mac): start at
    10 min, 90 s pause, jump, next film, MP4 HEVC with 5.1 sound, subtitles turned on by the receiver. Tap to picture:
    11 to 19 s with the receiver closed, 3 s with it open. The simulator's `android-tv` profile took 5.1 and passed
    what the TV refused: it now refuses it.
  - Not checked: a real iPhone, a Chromecast dongle, lips against sound by eye on the TV, a pause of many minutes (the
    receiver closes by itself at some point), and a source whose server asks for headers (its index is read without).
- First tests from a real iPhone (amended 2026-12-17, reports 57 to 59): pauses, timeline and HEVC played; three faults.
  - An HEVC film with subtitles got `LOAD_FAILED`, and the same film without them played. The master playlist named no
    codecs, so the receiver assumed H.264. Measured on the Philips: same HEVC stream and subtitles, without `CODECS`
    refused, with `CODECS="hvc1.2.4.L120.90,mp4a.40.2"` played. The master now names them from the stream's header
    (`MP4Codecs`).
  - The conversion that makes the first segment on its own never stopped: it converted and downloaded the whole film
    into nothing. The report showed three memory warnings. Measured in the simulator on a 15-minute film cast from
    10 min: the download now stops during a 70 s pause (205 MB, then flat), and the app stays near 190 MB.
  - A film cast while paused showed 0:00 on the phone until it played (the receiver says 0 s before), and the play
    button flickered back for an instant on resume (the receiver says BUFFERING first). Both fixed; checked on the TV.
  - An extension's subtitle file gave one line: its blank lines held spaces, or there were none. Lines are now read
    row by row, and a file that is not UTF-8 is read as Windows-1252, not ASCII.
- Second round on the real iPhone (reports 60 and 61): no crash on the phone (no crash log that day); the cast was
  lost, and chosen subtitles showed nothing.
  - The TV answered a pause with `APP_ERROR`, the stream still playing, and the phone took it for a refused stream:
    the film came back to the phone. Only an error answering the LOAD, or the TV's own player (request 0), or one
    before the film played, ends the cast now; others are noted.
  - Statuses the TV sent before a tap flipped the play button back and forth, and the viewer tapped a dozen times in
    two seconds. For 2 s after a tap, a status that contradicts it no longer changes the button.
  - A subtitle track whose index lists one line (a muxer that indexes the picture only) and a one-line extension file
    reached the TV empty, and each choice reloaded the film. Fewer than 3 lines is not sent; the film is not reloaded,
    and the track panel says « Ces sous-titres ne peuvent pas aller sur la TV ». The report now gives the extension
    file's size, type and first line. Lines in a file's blocks were not the cause: a real OpenSubtitles file reads
    1 445 lines. Not fixed: an embedded track the index does not list cannot go to the TV.
  - Checked on the Philips: a two-line track chosen during a cast leaves the film playing, with no new LOAD. Checked
    with a simulated receiver: an `APP_ERROR` answering a pause keeps the cast. Not seen on screen: the panel notice.
- Subtitles from any track of a Matroska film (amended 2026-12-17, owner: make subtitles work whatever it costs). The
  TV was never the limit: a Chromecast shows WebVTT, and the household's files are where subtitles were lost.
  `stream-formats.tsv` (39 files): 17 carry only Blu-ray picture subtitles (PGS), 15 pictures and text, 7 text
  only. Plaid sent text tracks whose every line the file's index lists, uncompressed; nothing else.
  - Every other text track, and every PGS track, is now read from the film's bytes as the conversion downloads them:
    the conversion's libVLC reads the film through a server on the phone (`SourceRelay`) that fetches each range
    from the source and shows the bytes to a streaming Matroska reader (`MatroskaBlockReader`) on the way. Nothing
    more is downloaded. Lines are known for the parts the conversion has passed; their WebVTT files last 10 s and a
    request waits up to 20 s for its part.
  - Compressed tracks (zlib, as mkvmerge writes them, and header stripping) are expanded (`MatroskaCompression`).
    Encrypted tracks are not read.
  - PGS pictures are decoded (`PGSPicture`: palette, objects, run lengths, dark letters on white) and read by Vision
    on the phone (`VNRecognizeTextRequest`, accurate, the track's language first). Nothing leaves the phone.
  - Checked: a real Blu-ray sample (ffmpeg's FATE `pgs_sub.sup`) decodes to the exact picture and Vision reads its
    Japanese line; a French PGS track made with known lines (accents, apostrophes, punctuation) reads back exactly,
    60 of 60 lines in the app, at the times the file gives (`ffprobe` agrees). A text track left out of the index
    (the owner's 4K film, report 61) is served line for line. The reader finds 60 of 60 lines whatever the chunks,
    and from the middle of a file. On the simulator, reading a picture takes about 0.45 s.
  - Not checked: the real TV (switched off when the build was ready), a zlib track written by mkvmerge (the unit
    test uses bytes from Python's zlib), VobSub (not read), and an MP4 film's own subtitle tracks (not read).
  - Cost: Vision runs on the phone for each picture line, a line every few seconds.

- **Amendment 2026-12-18: the cast starts playing, Control Center follows it, the app stays usable.** From a tester's
  two reports (Chromecast 2nd generation, CrKey 1.56):
  - That receiver answers a LOAD with `autoplay` on by PAUSED: the viewer had to press play. The sender now sends PLAY
    once when the first status after a LOAD says PAUSED while the viewer wants to play. The simulator's
    `chromecast-2` profile reproduces it (`scripts/cast-sim/check.sh chromecast-2 film.mkv`).
  - Control Center drew « pause » for the whole cast and sent pause twice in a row: iOS takes the button from the
    app's sound, and the keep-alive loop never stops. A pause while the cast is paused is now taken as play. The
    button's glyph can still read « pause » while the TV is paused: stopping the loop would let iOS suspend the app
    and drop the TV's link.
  - Now Playing follows the engine itself (Observation), not the player's view, so the lock screen keeps up in the
    background and with the player reduced.
  - During a cast or AirPlay video the player can be reduced (chevron): it stays alive, out of sight, and a mini
    player above the tab bar shows the title, the TV and play/pause; a tap opens the player again. It comes back by
    itself when the film returns to the phone. The film lives in `MobilePlayerHost`, not in the player's screen:
    reducing closes the full-screen cover and the film plays on, and the next episode loads while reduced.
  - 2026-12-18, owner's ask: the player reduces the same way when the film plays on the iPhone, as a music app's bar:
    the sound goes on while the viewer browses, the poster and the episode show in the bar, and leaving the app while
    reduced opens no Picture in Picture window (`PictureInPicture.startsByItself`). It opens by itself again only
    when a film comes back from a TV.
  - The bar is the tab bar's own accessory (`tabViewBottomAccessory`, iOS 26.1+), in Liquid Glass, folded into the
    tab bar's row on scroll; a capsule above the tabs before 26.1. The player grows out of it and shrinks back with a
    zoom transition, and a swipe down reduces it. A one-time tip on the « réduire » button says how it differs from
    Picture in Picture (the bar: the film goes on while browsing Plaid; PiP: the picture over other apps).
  - Review of the reduced player, same day. A film started from a page while another was reduced left the first one
    playing and saved its position under the new title: `PlaybackCoordinator.onClose` now ends the reduced film
    while its session is still set. A profile change closes it first, in the profile that started it. Reduced on the
    phone, the picture is decoded for 3 minutes more, then turned off as in the background. Now Playing is refreshed on
    a change of state or of 5 s step, not on every clock update. The tab bar folds on scroll only while the bar is
    there. Checked by `UITests/MobileSources/MiniPlayerTests.swift` on a simulator (film on the phone, next episode
    while reduced, cast to `scripts/cast-sim`).
  - 2026-12-19: a title started while another plays reduced asks first (« Remplacer la lecture en cours ? »,
    `PlaybackCoordinator.confirmReplacing`); the same film asked again opens its player. The tip is a `TipView` in the
    player's page: as a popover it took the viewer's first tap. A pause from Control Center while the cast is paused
    plays, except with headphones on the phone: taking AirPods off sends a pause too. Still open: the glyph reads
    « pause » while a cast is paused, because iOS takes it from the app's sound (`playbackState` is macOS only) and
    the keep-alive loop plays. Stopping the loop while paused needs a check on a real iPhone that the app is not
    suspended and that the loop starts again in the background.
  - 2026-12-19, owner's ask (« the same behaviour as Apple Music »): the bar stays in the tab bar's accessory slot
    while the player is open too, under it. Shown only once reduced, the bar did not exist when the zoom transition
    looked for it: a screen recording of the simulator showed the player growing out of the middle of the screen and
    shrinking back there. With the bar always there, the player grows out of it, shrinks back into it, and a swipe
    down follows the finger into it.
  - Same day, after the owner saw the first reduction still go to the middle: iOS takes the screen under a full-screen
    cover away while the cover is up, so the zoom could not count on the bar. The player is now laid over the tabs
    (`ExpandingPlayer`): it grows out of the bar's frame, shrinks back into it, follows a swipe down, and is never
    clipped once whole. With Reduce Motion it fades instead. The bar exists from « Lecture » on, and the player rises
    a frame after it. Picture in Picture no longer starts by itself while AirPlay takes the sound or the picture. Freeze exception on the owner's go (ADR 0095).

## Consequences

- Apple TV: only while Plaid is open there. Chromecast: the phone does the conversion, on the same Wi-Fi, and keeps
  doing it locked or behind another app (amendment of 2026-12-14); a heavy 4K file may stutter on an older phone.
- An open Apple TV makes one small request every 5 seconds (about 720 an hour), well within the Workers free plan
  for a household.
- The request carries the source URL, which may embed the account's debrid key: it stays in the account's own
  rows and is readable only by its screens.
- The Samsung TV app (ADR 0059) can become a target later by polling the same route.
