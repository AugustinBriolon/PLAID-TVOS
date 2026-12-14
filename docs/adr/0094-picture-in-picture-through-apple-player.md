# 94. Picture in Picture takes libVLC's own pictures, drawn through an Apple display layer

Date: 2026-12-14

## Status

Accepted. Replaces the first decision recorded under this number the same day (hand the film to Apple's player
through the phone's HLS conversion), after the owner tried it on an iPhone.

## Context

- Keeping a film on screen while using another app on iPhone or iPad needs Picture in Picture (PiP). iOS only offers
  it for an `AVPlayerLayer` or for an `AVSampleBufferDisplayLayer` fed by the app.
- Playback goes through libVLC (VLCKit 3.7.3), which draws into its own view. Its headers and binary were searched on
  2026-12-14: no PiP support. VLCKit 4 has one, but is an alpha and changes the whole engine API, Apple TV included.
- First try, shipped to the owner's iPhone on 2026-12-14: on the PiP button, stop libVLC, convert the film to HLS on
  the phone (the AirPlay video conversion) and play it in AVPlayer; reopen libVLC on the way back. The owner's
  verdict: slow to open, jerky in the window, a reload on the way back, and no window when simply leaving the app.
  All four come from changing player: iOS opens the window by itself only for a layer that already shows the film.
- App Review (guidelines of 2026-10-16, read 2026-12-14): 2.5.4 the `audio` background mode is already declared, and
  Apple's PiP documentation requires that mode; 2.3.1 the feature is visible (a button) and goes in the review notes;
  2.5.1 only public Apple API is used (libVLC's C functions are libVLC's public API, reached with `dlsym` because
  VLCKit 3 leaves them out of its module); 5.2.2/5.2.3 trailers open in the YouTube app and never go to the window.

## Decision

- On iPhone and iPad, libVLC no longer draws into its own view. `VLCFrameSink` (`Mobile/`) registers libVLC's
  video callbacks (`libvlc_video_set_callbacks`): libVLC copies each picture, subtitles blended in, into a
  `CVPixelBuffer` from a pool, and the sink enqueues it at once on an `AVSampleBufferDisplayLayer`, the player's
  video view. libVLC keeps the clock and the sound. One path for the app and for the window.
- `Mobile/PictureInPicture.swift` gives that layer to `AVPictureInPictureController`. The window opens from the
  « Image dans l’image » button, and by itself when the viewer leaves the app while the film plays
  (`canStartPictureInPictureAutomaticallyFromInline`), never while the film is on a TV or a Chromecast. Its play,
  pause and skip buttons drive the engine. « Back to the app » keeps playing; closing the window pauses the film.
- Pixel layout (`FramePixelFormat`, tested), chosen from what the decoder gives libVLC: eight-bit films are asked as
  NV12; ten-bit pictures as P010; the eight-bit BGRA an iPhone's hardware decoder gives for a ten-bit HEVC film
  (`CVPB`, seen on an iPhone 16 Pro) is taken as it comes, with no conversion. The layer only shows HDR when told
  how to read the numbers: the engine reads the film's Matroska header (`MatroskaHead.videoTransfer`: PQ or HLG) and
  the sink tags each picture.
- While the window is open, the background timer that turns the video track off after three minutes does not fire.
- A libVLC build without the callbacks draws into the view as before, with no PiP. `PLAID_DEBUG_VLC_VIEW=1` forces
  that in debug builds, and `PLAID_DEBUG_FRAME_SINK=1` prints pictures shown, refused and lost and the thermal state
  every 5 s, to compare the two paths on the same film.
- Kept from the first try: `AirPlayVideoPlayback` observes its item's status, so a stream the player refuses is seen
  in a second, and a film coming back from AirPlay video reopens with the sound and subtitle tracks the viewer had.
- Thresholds that send this back to the owner: dropped pictures on 4K HEVC, thermal state « serious » within ten
  minutes, or HDR that looks worse than before.

## Consequences

- No hand-off: the window opens at once, the film does not reload on the way back, and image subtitles (PGS) are in
  the picture like text ones.
- Every picture is copied once by the processor, where libVLC's own view drew decoded pictures directly: more
  battery and heat, most on 4K. Measured on an iPhone 16 Pro on 2026-12-14 (`PLAID_DEBUG_FRAME_SINK`): a 720p H.264
  film and a 4K HEVC HDR10 film each held 24 pictures a second for their two minutes, none refused, at most one
  lost at the start, thermal state nominal. Ten minutes and a film from the network were not measured.
- HDR pictures are tagged PQ or HLG for films whose header says so; libVLC's view did its own conversion to
  standard range. Whether the result looks right on the iPhone's screen is the owner's eye to judge: no tool here
  sees it. A ten-bit film whose header is silent is shown untagged.
- Subtitles are drawn at the film's resolution, not the screen's: on a low-resolution film they are softer.
- The Apple TV app is untouched.
