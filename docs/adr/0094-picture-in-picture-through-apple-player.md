# 94. Picture in Picture hands the film to Apple's player through the phone's own HLS conversion

Date: 2026-12-14

## Status

Accepted. Builds on the AirPlay video conversion (ADR 0084 and the `Mobile/Cast` HLS stream).

## Context

- Keeping a film on screen while using another app on iPhone or iPad needs Picture in Picture (PiP). iOS only offers it
  for an `AVPlayerLayer` or for an `AVSampleBufferDisplayLayer` fed by the app.
- Playback goes through libVLC (VLCKit 3.7.3), which draws into its own view and has no PiP. AVPlayer cannot open
  the MKV files extensions return, but the iPhone already converts them to HLS on the phone for AirPlay video
  (`AirPlayVideoSession`, served by `LocalMediaServer`), with the chosen sound and, for indexed films, text subtitles.
- Two routes were tried on 2026-12-14:
  - A: libVLC decodes into memory buffers (`vmem` callbacks) that the app copies into an
    `AVSampleBufferDisplayLayer`. The spike drew the picture, but every frame is copied on the CPU, HDR is lost,
    the window's play and skip buttons need a playback delegate kept in step with libVLC, and libVLC's callback
    order (unlock before display) crashed the first version. Too fragile to ship; the spike was deleted.
  - B: hand the film to AVPlayer for the time of the window, with the AirPlay conversion pointed at the loopback.
- App Review (guidelines of 2026-10-16, read 2026-12-14): 2.5.4 the `audio` background mode is already declared, and
  Apple's PiP documentation requires that mode; 2.3.1 the feature is visible (a button) and goes in the review notes; 5.2.2/5.2.3
  only the viewer's extension films go to PiP, never a YouTube trailer (trailers open in the YouTube app, so
  YouTube's API terms III.E.1 and III.I.6–9 are untouched).

## Decision

- Route B. `VLCPlayerEngine.beginPictureInPicture()` stops libVLC and plays the same film in
  `AirPlayVideoPlayback(onThisDevice: true)`: AirPlay off on that player, the stream read on `127.0.0.1` (works
  without Wi-Fi), no wait for a TV to take the picture. `Mobile/PictureInPicture.swift` puts that player's layer over
  the libVLC view and starts the window as soon as `isPictureInPicturePossible` turns true.
- Leaving the window calls `endPictureInPicture(keepsPlaying:)`: libVLC opens the film again at the second Apple's
  player reached, with the sound and subtitle tracks the viewer had (`reopen`, also used when AirPlay video ends).
  « Back to the app » keeps playing; closing the window leaves the film paused there.
- The button (« Image dans l’image », `pip.enter`) shows only when `PictureInPictureEligibility.isOffered` says so:
  PiP supported by the device, the film not on a TV or Chromecast, a known length, H.264 or HEVC video, a sound track
  the conversion can carry, and no bitmap subtitle (PGS, VobSub, DVB, XSUB) chosen, since only text subtitles can be
  carried. Pure, tested in `PictureInPictureEligibilityTests`.
- A conversion that fails (Apple's player refuses the stream, or nothing plays within 25 s) gives the film back to
  libVLC where it was, and hides the button for that film. `AirPlayVideoPlayback` now observes the item's status, so a
  refusal is seen at once instead of waiting for the time observer, which stays silent on a refused stream; AirPlay
  to a TV gains the same.
- No automatic PiP when the app goes to the background: the viewer asks for it. PiP is not a cast: no cast
  diagnostic is started, none is sent, and the AirPlay outcome memory is not touched.
- iPhone and iPad only. tvOS has no use for it here.

## Consequences

- The window opens about a second after the tap on a local H.264 film (simulator, 2026-12-14); a network film takes
  as long as the conversion needs to start.
- In the window: text subtitles only for films with a Matroska index plan (the AirPlay rule); HDR follows what the
  AirPlay conversion keeps; the picture changes source once each way (a short cut).
- The simulator's AVPlayer refuses the 4K HEVC Main 10 test film (`CoreMediaErrorDomain -12927`): the fallback was
  seen working there. Whether real iPhones accept it, and the window's own buttons (pause, skip, close, back to the
  app), need a check on a real iPhone: taps on the PiP window do not reach apps in the simulator.
