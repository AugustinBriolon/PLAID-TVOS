# 60. « Lire sur… »: hand playback to Plaid on an Apple TV, not to AirPlay or Chromecast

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
- AirPlay and Chromecast are not offered; the sheet says why in one line.

## Consequences

- Works only towards Plaid on Apple TV, and only while Plaid is open there.
- An open Apple TV makes one small request every 5 seconds (about 720 an hour), well within the Workers free plan
  for a household.
- The request carries the source URL, which may embed the account's debrid key: it stays in the account's own
  rows and is readable only by its screens.
- The Samsung TV app (ADR 0059) can become a target later by polling the same route.
