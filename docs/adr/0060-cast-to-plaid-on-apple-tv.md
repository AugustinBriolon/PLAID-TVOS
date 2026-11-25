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

- « Lire sur… » in the iPhone/iPad player lists the account's Apple TVs (`/api/devices`, model « Apple TV »,
  awake when seen in the last 6 minutes) and hands over a `CastRequest`: the title, the episode, the exact source,
  the position and the audio and subtitle choices.
- The Worker keeps it in `cast_requests` (migration 0011): one pending request per screen, the newest wins,
  dropped after 2 minutes so a TV opened later never starts a film by surprise, handed over once.
- The Apple TV app asks `GET /api/cast/next` every 5 seconds while it is open (tvOS apps do not run in the
  background), then plays that source 5 seconds before the phone's position, with its tracks. The phone follows
  `GET /api/cast/status` for 8 seconds, closes its player once the TV has picked the request up, and otherwise
  says to open Plaid on the TV.
- Chromecast (amended the same day, owner's request): libVLC's own Chromecast output, already in MobileVLCKit
  (`stream_out_chromecast`, discovery by `bonjour_renderer`), takes over the phone's player: it remuxes the Matroska
  file and converts unsupported audio on the phone while it streams over the Wi-Fi. The file reopens at the same
  second on the Chromecast; the phone keeps the controls. iOS asks for local network access
  (`NSLocalNetworkUsageDescription`, `NSBonjourServices: _googlecast._tcp`).
- AirPlay is not offered: libVLC has no AirPlay video output.

## Consequences

- Apple TV: only while Plaid is open there. Chromecast: the phone does the conversion, so it must stay awake, in
  Plaid and on the same Wi-Fi; a heavy 4K file may stutter on an older phone.
- An open Apple TV makes one small request every 5 seconds (about 720 an hour), well within the Workers free plan
  for a household.
- The request carries the source URL, which may embed the account's debrid key: it stays in the account's own
  rows and is readable only by its screens.
- The Samsung TV app (ADR 0059) can become a target later by polling the same route.
