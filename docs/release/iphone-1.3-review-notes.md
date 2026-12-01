# iPhone 1.3: review notes to submit

The iPhone 1.3 store version does not exist yet. When it is created, paste the paragraph below into its App Review
notes, after the demo-account paragraph, and check the App Privacy answers are published first
(`docs/release/app-privacy.json`: Other Diagnostic Data). The same text is already in the TestFlight beta review
notes since 2026-11-29.

Why (App Review gate, `.claude/CLAUDE.md`): builds from 202611282355 send each cast's diagnostic to the server
without anything on screen saying so (ADR 0060). Guideline 2.3.1 asks for such a feature to be described to the
reviewer, and 5.1.1 for the data to be declared.

> Cast diagnostics (iPhone/iPad): when playback is sent to a Chromecast (player > TV icon > Lire sur…), the app
> records what its player reports about that cast (device name, formats, errors; source addresses cut to their
> domain) and sends it to our server when the cast ends, for signed-in accounts only, so we can fix casts that fail.
> It is declared as Other Diagnostic Data in App Privacy and in the privacy policy. The same log can be exported in
> Réglages > Lecture > Exporter le diagnostic du cast.

## AirPlay video (builds from 2026-11-30)

Why (App Review gate): the player now converts the film it plays so an AirPlay TV can show it (ADR 0060). Guideline
2.3.1 asks for new features to be described; 5.2.3 is about converting media from third-party sources, so the notes
say what is converted, for whom and that nothing is kept; 5.1.1 asks the local network purpose string to say why.

> AirPlay video (iPhone/iPad): when the viewer picks an AirPlay TV with the AirPlay button of Plaid's player, the
> film the viewer is already watching (from the viewer's own sources, as in the player) is rewrapped on the phone, as
> it plays, into a format AirPlay accepts, and the TV reads it from the phone over the local network. Nothing is
> saved: only the next two minutes and the last minute exist, in the app's temporary folder, and they are deleted when
> playback stops. There is no download or export. It can be turned off in Réglages > Lecture > Vidéo en AirPlay; off,
> AirPlay sends the sound only. The local network permission says so.

## Source picker (builds from 2026-12-01, iPhone, iPad and Apple TV)

Why (App Review gate): the manual source picker now describes each source in plain words instead of its raw name.
Guideline 2.3.1 asks for product changes to be described. 5.2.3: the picker shows the viewer's own extension name,
never the site a source came from, and adds no download or conversion.

> Source picker (Lecture > Choisir une source): each source the viewer's own extensions return is now described in
> plain words (resolution and HDR, origin such as Blu-ray or web, sound, languages, subtitles, size) with filters by
> resolution and French audio. The reading happens on the device from the names the extensions already send; nothing
> new is sent off the device and nothing is downloaded.

## Playback and library features (builds from 2026-12-01, iPhone, iPad and Apple TV)

Why (App Review gate): ten viewer-facing changes, checked against the guidelines on 2026-12-01.
- 2.3.1: each is visible in the app and described below.
- 2.5.1: public APIs only.
  - Frame-rate matching uses AVDisplayManager and AVDisplayCriteria.
  - The system caption style uses MediaAccessibility.
  - Stream headers are passed as libVLC media options. AVFoundation's undocumented `AVURLAssetHTTPHeaderFieldsKey` was deliberately not used.
- 2.5.4: no new background mode.
- 5.1.1: nothing new leaves the device.
  - The profile code is a salted hash in the device's Keychain.
  - « Prochains épisodes » calls TMDB, like the title pages already do.
  - Extension subtitles are read from the viewer's own extensions, like their streams.
- 5.2.3: nothing is saved, converted or downloaded. A subtitle file from an extension is only shown during playback.

> Playback and library (Réglages > Lecture, Réglages > Métadonnées, track panel, profile editor, Ma liste):
>
> - **Next-episode countdown.** The viewer chooses the delay before the next episode starts during the credits (off, or 5 to 30 s).
> - **Subtitle offset.** Subtitles can be shifted earlier or later from the track panel, for the current film only.
> - **System caption style.** Subtitles can use the caption style set in the system's Accessibility settings.
> - **Frame-rate matching (Apple TV).** The TV switches to the film's frame rate when « Adapter au contenu » is on in the system settings.
> - **Extension subtitles.** When a film has no subtitle in the viewer's language, the player shows one offered by the viewer's own extensions.
> - **Same release for the next episode.** The next episode prefers a source from the same release as the one playing.
> - **Spoiler hiding.** « Masquer les spoilers » blurs episodes not started yet.
> - **Profile code.** A profile can be protected by a four-digit code, kept on this device only.
> - **Upcoming episodes.** Ma liste shows the next announced episodes of followed series, with dates from TMDB.
