import Testing
@testable import Plaid

/// Track names taken from real files returned by the user's extension (ffprobe titles).
struct TrackSelectorTests {
    let remuxAudio = [
        MediaTrack(id: -1, name: "Disable"),
        MediaTrack(id: 1, name: "DTS-HD Master Audio 5.1 - Français (VFF) @ 3584 kb/s - [French]"),
        MediaTrack(id: 2, name: "AC3 / Dolby Digital 5.1 - Français (VFQ) @ 640 kb/s - [French]"),
        MediaTrack(id: 3, name: "TrueHD Atmos 7.1 - Anglais (VO) @ 3462 kb/s - [English]"),
        MediaTrack(id: 4, name: "EAC3 / Dolby Digital Plus Atmos - Anglais (VO) @ 768 kbps - [English]"),
        MediaTrack(id: 5, name: "DTS 2.0 - Français (VFF Audio Description) @ 768 kb/s - [French]"),
        MediaTrack(id: 6, name: "DTS 2.0 - Anglais (Commentaire Réalisateur) @ 255 kb/s - [English]"),
    ]

    let remuxSubtitles = [
        MediaTrack(id: -1, name: "Disable"),
        MediaTrack(id: 10, name: "PGS Français (VFF) [Forced] - [French]"),
        MediaTrack(id: 11, name: "PGS Français (VFF) [Full] - [French]"),
        MediaTrack(id: 12, name: "SRT Français (VFF) [Forced] - [French]"),
        MediaTrack(id: 13, name: "SRT Français (VFF) [Full] - [French]"),
        MediaTrack(id: 14, name: "SRT Français (VFF) [SDH] - [French]"),
        MediaTrack(id: 15, name: "SRT Anglais [Full] - [English]"),
        MediaTrack(id: 16, name: "SRT Français (VFF) [Commentaire Réalisateur] - [French]"),
    ]

    @Test func picksFrenchMainAudioAndNeverDescriptionOrCommentary() {
        let audio = TrackSelector.preferredAudio(remuxAudio)
        #expect(audio?.id == 1)
    }

    @Test func frenchAudioGetsOnlyForcedTextSubtitles() {
        let audio = TrackSelector.preferredAudio(remuxAudio)
        #expect(TrackSelector.preferredSubtitle(remuxSubtitles, audio: audio)?.id == 12)
    }

    @Test func originalAudioGetsFullFrenchTextSubtitles() {
        let english = [MediaTrack(id: 1, name: "E-AC3 5.1 - [English]")]
        let subtitles = [
            MediaTrack(id: 2, name: "English - [English]"),
            MediaTrack(id: 3, name: "English SDH - [English]"),
            MediaTrack(id: 4, name: "French Canadian - [French]"),
            MediaTrack(id: 5, name: "French European - [French]"),
        ]
        let audio = TrackSelector.preferredAudio(english)
        #expect(audio?.id == 1)
        #expect(TrackSelector.preferredSubtitle(subtitles, audio: audio)?.id == 5)
    }

    @Test func noMatchingSubtitleMeansOff() {
        let audio = MediaTrack(id: 1, name: "English - [English]")
        #expect(TrackSelector.preferredSubtitle([MediaTrack(id: 2, name: "Deutsch - [German]")], audio: audio) == nil)
        #expect(TrackSelector.preferredSubtitle([], audio: audio) == nil)
    }

    @Test func prefersDolbyOverDTSAtSameLanguage() {
        let tracks = [MediaTrack(id: 1, name: "DTS 5.1 - [French]"), MediaTrack(id: 2, name: "AC3 5.1 - [French]")]
        #expect(TrackSelector.preferredAudio(tracks)?.id == 2)
    }

    @Test func subtitleModeOffAlwaysReturnsNil() {
        let audio = TrackSelector.preferredAudio(remuxAudio)
        let sub = TrackSelector.preferredSubtitle(remuxSubtitles, audio: audio, mode: .off, language: "fr", audioLanguage: "fr")
        #expect(sub == nil)
    }

    @Test func subtitleModeAlwaysOnPicksFullEvenWithMatchingAudio() {
        let audio = TrackSelector.preferredAudio(remuxAudio)
        let sub = TrackSelector.preferredSubtitle(remuxSubtitles, audio: audio, mode: .alwaysOn, language: "fr", audioLanguage: "fr")
        // Should select full French subtitle (id: 13, SRT VFF Full), NOT forced (id: 12)
        #expect(sub?.id == 13)
    }

    @Test func picksEnglishAudioWhenRequested() {
        let audio = TrackSelector.preferredAudio(remuxAudio, language: "en")
        // Tracks 3 and 4 are English; 4 is EAC3 Dolby which gets +20 over TrueHD track 3
        #expect(audio?.id == 4)
    }
}

/// Names taken from real files returned by the user's extension: the language in French, then only what changes the
/// choice (VO, Québec, audiodescription, forced, hearing impaired, commentary).
struct TrackDisplayTests {
    @Test(arguments: [
        ("Européenne - [French]", "Français"),
        ("Européenne descriptive [French]", "Français · Audiodescription"),
        ("VO - English", "Anglais (VO)"),
        ("Descriptive VO - English", "Anglais (VO) · Audiodescription"),
        ("DTS-HD Master Audio 5.1 - Français (VFF) @ 3584 kb/s - [French]", "Français"),
        ("EAC3 / Dolby Digital Plus Atmos - Anglais (VO) @ 768 kbps - [English]", "Anglais (VO)"),
        ("Français (VFQ) - [French]", "Français (Québec)"),
        ("PGS Français (VFF) [Forced] - [French]", "Français · Forcés"),
        ("SRT Anglais [SDH] - [English]", "Anglais · Malentendants"),
        ("Commentary - [English]", "Anglais · Commentaires"),
        ("English", "Anglais"),
        ("Track 1 - [French]", "Français"),
        ("European - [Spanish]", "Espagnol"),
        ("Forced - [French]", "Français · Forcés"),
        ("Track 4", "Piste 4"),
        ("Castellano - [Spanish]", "Espagnol (Espagne)"),
        ("Latino - [Spanish]", "Espagnol (Amérique latine)"),
        ("[Deutsch]", "Allemand"),
        ("[Português]", "Portugais"),
        ("Stereo", "Stereo"),
    ])
    func keepsTheLanguageAndWhatMatters(raw: String, expected: String) {
        #expect(TrackDisplay.title(raw) == expected)
    }

    @Test func tracksWithTheSameTitleAreToldApartByFormatThenNumber() {
        let titles = TrackDisplay.titles(for: [
            MediaTrack(id: 1, name: "DTS-HD Master Audio 5.1 - Français (VFF) - [French]"),
            MediaTrack(id: 2, name: "AC3 5.1 - Français (VFF) - [French]"),
            MediaTrack(id: 3, name: "VO - English"),
            MediaTrack(id: 4, name: "Track 4 - [German]"),
            MediaTrack(id: 5, name: "Track 5 - [German]"),
        ])
        #expect(titles == [1: "Français · DTS-HD", 2: "Français · AC3", 3: "Anglais (VO)", 4: "Allemand · Piste 1", 5: "Allemand · Piste 2"])
    }

    @Test func subtitlesAreToldApartByPictureOrTextAndAPlainOneKeepsItsTitle() {
        let titles = TrackDisplay.titles(for: [
            MediaTrack(id: 1, name: "PGS - [French]"),
            MediaTrack(id: 2, name: "SRT - [French]"),
            MediaTrack(id: 3, name: "[French]"),
        ])
        #expect(titles == [1: "Français · Image", 2: "Français · Texte", 3: "Français"])
    }

    @Test func aFlagFollowsTheVariantAndOtherLanguagesGetTheGlobe() {
        func flag(_ name: String) -> String? { TrackDisplay.flag(for: MediaTrack(id: 0, name: name)) }
        #expect(flag("PGS - [French]") == "🇫🇷")
        #expect(flag("VFQ - [French]") == "🇨🇦")
        #expect(flag("Latino - [Spanish]") == "🇲🇽")
        #expect(flag("[Arabic]") == "🌐")
        #expect(flag("[Chinese]") == "🌐")
        #expect(flag("[Indonesian]") == "🌐")
        #expect(flag("Stereo") == nil)
    }

    @Test func frenchComesFirstThenEachLanguageTogether() {
        let ordered = TrackDisplay.ordered([
            MediaTrack(id: 1, name: "[English]"), MediaTrack(id: 2, name: "Forced - [French]"),
            MediaTrack(id: 3, name: "Track 9"), MediaTrack(id: 4, name: "SDH - [English]"),
            MediaTrack(id: 5, name: "[German]"), MediaTrack(id: 6, name: "[French]"),
        ])
        #expect(ordered.map(\.id) == [2, 6, 1, 4, 5, 3])
    }

    @Test func neverReturnsAnEmptyTitle() {
        #expect(TrackDisplay.title(" - [French]") == "Français")
        #expect(!TrackDisplay.title("   ").isEmpty)
    }
}

struct TrackResyncTests {
    /// The defaults applied as playback starts must not seek: it froze the picture for 0.65 to 1.8 s.
    @Test func onlyAChangeInTheMiddleOfAFilmResyncs() async {
        #expect(!(await VLCPlayerEngine.shouldResync(playedSeconds: 0)))
        #expect(!(await VLCPlayerEngine.shouldResync(playedSeconds: 2.9)))
        #expect(await VLCPlayerEngine.shouldResync(playedSeconds: 3))
        #expect(await VLCPlayerEngine.shouldResync(playedSeconds: 600))
    }

    /// libVLC's cast opens the film again on the new sound track: the source's own options stay, one track is named.
    @Test func aCastStartedAgainNamesOnlyTheLastSoundTrack() {
        let source = [":http-referrer=https://example.org", ":audio-track-id=1"]
        #expect(CastCompatibility.libVLCOptions(source, audioTrack: 2) == [":http-referrer=https://example.org", ":audio-track-id=2"])
        #expect(CastCompatibility.libVLCOptions([], audioTrack: 3) == [":audio-track-id=3"])
    }
}

struct RememberedTrackTests {
    private let tracks = [MediaTrack(id: -1, name: "Disable"), MediaTrack(id: 3, name: "VO - English"), MediaTrack(id: 4, name: "Européenne - [French]")]

    @Test func aRememberedTitleFindsItsTrackAgain() {
        #expect(TrackSelector.track(titled: "Français", in: tracks)?.id == 4)
        #expect(TrackSelector.track(titled: "Anglais (VO)", in: tracks)?.id == 3)
        // Another release without that language: the default rule applies instead.
        #expect(TrackSelector.track(titled: "Coréen", in: tracks) == nil)
        #expect(TrackSelector.track(titled: nil, in: tracks) == nil)
    }
}

