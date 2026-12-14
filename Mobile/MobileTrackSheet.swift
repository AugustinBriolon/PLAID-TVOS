import SwiftUI

/// « Audio et sous-titres »: one sheet, one section each, so the two lists never mix and a remux with thirty subtitle
/// tracks scrolls instead of filling a menu. Choosing does not close it: viewers often change both.
struct MobileTrackSheet: View {
    let audio: [MediaTrack]
    let subtitles: [MediaTrack]
    let selectedAudio: Int32
    let selectedSubtitle: Int32
    let chooseAudio: (Int32) -> Void
    let chooseSubtitle: (Int32) -> Void
    /// Seconds the subtitles are shifted by, and one step of it: -1 earlier, +1 later. Nil hides the control.
    var subtitleDelay: Double = 0
    var moveSubtitleDelay: ((Int) -> Void)?
    /// Why subtitles cannot be chosen now (a Chromecast shows none); replaces their list.
    var subtitlesNotice: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let audioChoices = audio.filter { $0.id >= 0 }
                if !audioChoices.isEmpty {
                    Section("Audio") {
                        rows(audioChoices, selected: selectedAudio, choose: chooseAudio)
                    }
                }
                let subtitleChoices = subtitles.filter { $0.id >= 0 }
                if !subtitleChoices.isEmpty, let subtitlesNotice {
                    Section("Sous-titres") { Text(subtitlesNotice).foregroundStyle(Theme.Palette.textSecondary) }
                } else if !subtitleChoices.isEmpty {
                    Section("Sous-titres") {
                        // VLC lists "Disable" as id -1: first, as « Désactivés » like on Apple TV.
                        row("Désactivés", flag: nil, isSelected: selectedSubtitle < 0) { chooseSubtitle(-1) }
                        rows(subtitleChoices, selected: selectedSubtitle, choose: chooseSubtitle)
                    }
                    if selectedSubtitle >= 0, let moveSubtitleDelay {
                        Section {
                            HStack {
                                Text("Décalage")
                                Spacer()
                                Text(SubtitleDelay.title(subtitleDelay))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.Palette.textSecondary)
                                    .contentTransition(.numericText())
                                Stepper("Décalage") { moveSubtitleDelay(1) } onDecrement: { moveSubtitleDelay(-1) }
                                    .labelsHidden()
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityValue(SubtitleDelay.spokenValue(subtitleDelay))
                            .accessibilityAdjustableAction { $0 == .increment ? moveSubtitleDelay(1) : moveSubtitleDelay(-1) }
                        } footer: {
                            Text("« − » si les sous-titres arrivent après les voix, « + » s’ils arrivent avant. Pour ce film uniquement.")
                        }
                    }
                }
            }
            .navigationTitle("Audio et sous-titres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func rows(_ tracks: [MediaTrack], selected: Int32, choose: @escaping (Int32) -> Void) -> some View {
        // Titles over the file's order, as the player remembers them; shown grouped by language.
        let titles = TrackDisplay.titles(for: tracks)
        return ForEach(TrackDisplay.ordered(tracks)) { track in
            row(titles[track.id] ?? track.name, flag: TrackDisplay.flag(for: track), isSelected: track.id == selected) {
                choose(track.id)
            }
        }
    }

    private func row(_ title: String, flag: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xs) {
                // Same width with or without a flag, so the names line up.
                Text(flag ?? "").frame(width: 28, alignment: .leading)
                    .accessibilityHidden(true)
                // Wraps: the end of a track name (« · Piste 2 », « Malentendants ») is what tells two apart.
                Text(title).lineLimit(2)
                Spacer(minLength: Theme.Spacing.xs)
                Image(systemName: "checkmark").opacity(isSelected ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.Palette.textPrimary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#if DEBUG
/// `PLAID_DEBUG_TRACK_SHEET=demo|worst|empty|one`: shows the sheet over the home screen with that data, to check
/// the layout without a stream. Never in release builds.
enum TrackSheetFixture: String {
    case demo, worst, empty, one

    static var requested: TrackSheetFixture? {
        ProcessInfo.processInfo.environment["PLAID_DEBUG_TRACK_SHEET"].flatMap(TrackSheetFixture.init)
    }

    var audio: [MediaTrack] {
        switch self {
        case .demo: return tracks(["Disable", "Français - [French]", "Anglais - [English]"])
        case .one: return tracks(["Disable", "E-AC3 5.1 - [French]"])
        case .empty: return []
        case .worst:
            // A Blu-ray remux: two French dubs, two English tracks differing only by format, a commentary,
            // an audio description, and languages VLC names by code only.
            return tracks(["Disable", "VFF - E-AC3 5.1 - [French]", "VFQ - AC3 5.1 - [French]",
                           "TrueHD Atmos 7.1 - [English]", "DTS-HD MA 5.1 - [English]",
                           "Commentaire audio de Christopher Nolan et Emma Thomas - [English]",
                           "Audiodescription - [French]", "[Deutsch]", "[Italiano]", "Castellano - [Spanish]",
                           "Latino - [Spanish]", "[Japanese]", "[Russian]", "[Português]"])
        }
    }

    var subtitles: [MediaTrack] {
        switch self {
        case .demo: return tracks(["Disable", "Français - [French]", "Anglais - [English]"])
        case .one: return tracks(["Disable", "[French]"])
        case .empty: return tracks(["Disable"])
        case .worst:
            let languages = ["French", "English", "German", "Italian", "Spanish", "Portuguese", "Dutch", "Swedish",
                             "Danish", "Finnish", "Norwegian", "Polish", "Czech", "Hungarian", "Greek", "Turkish",
                             "Hebrew", "Arabic", "Chinese", "Korean", "Japanese", "Thai", "Vietnamese", "Indonesian"]
            return tracks(["Disable", "Forced - [French]", "SDH - [French]", "PGS - [French]", "SRT - [French]",
                           "Forced - [English]", "SDH - [English]"] + languages.map { "[\($0)]" })
        }
    }

    private func tracks(_ names: [String]) -> [MediaTrack] {
        names.enumerated().map { MediaTrack(id: Int32($0.offset) - 1, name: $0.element) }
    }
}
#endif

extension View {
    /// Debug builds only: `PLAID_DEBUG_TRACK_SHEET` replaces the app with the track sheet over a black screen, filled
    /// with a fixture (see `TrackSheetFixture`), so no sign-in or stream is needed to check its layout.
    @ViewBuilder
    func debugTrackSheet() -> some View {
        #if DEBUG
        if let fixture = TrackSheetFixture.requested {
            Color.black.ignoresSafeArea().sheet(isPresented: .constant(true)) {
                MobileTrackSheet(audio: fixture.audio, subtitles: fixture.subtitles, selectedAudio: 1,
                                 selectedSubtitle: fixture.subtitles.count > 3 ? 3 : -1,
                                 chooseAudio: { _ in }, chooseSubtitle: { _ in },
                                 // `PLAID_DEBUG_TRACK_SHEET_CAST=1`: the sheet as during a Chromecast cast.
                                 subtitlesNotice: ProcessInfo.processInfo.environment["PLAID_DEBUG_TRACK_SHEET_CAST"] == nil
                                     ? nil : CastCompatibility.subtitlesNotCastNotice)
                    .presentationDetents([.large])
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
