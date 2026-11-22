import Foundation
import Testing
@testable import Plaid

/// Subtitle appearance: two choices for the viewer, turned into libVLC renderer options.
@MainActor
struct SubtitleStyleTests {
    private let screens: [SubtitleStyle.Screen] = [.television, .tablet, .phone]

    @Test func everySizeIsSmallerThanLibVLCsDefaultOnATelevision() {
        // libVLC draws a line at 1/16 of the picture: the size the owner found too large.
        for size in SubtitleSize.allCases {
            #expect(SubtitleStyle(size: size).lineDivisor(on: .television) > 16, "\(size)")
        }
    }

    @Test func aLargerChoiceDrawsLargerTextOnEveryScreen() {
        for screen in screens {
            let divisors = SubtitleSize.allCases.map { SubtitleStyle(size: $0).lineDivisor(on: screen) }
            #expect(divisors == divisors.sorted(by: >), "small, medium, large on \(screen): \(divisors)")
        }
    }

    @Test func theSameChoiceIsDrawnLargerOnASmallerScreen() {
        for size in SubtitleSize.allCases {
            let style = SubtitleStyle(size: size)
            #expect(style.lineDivisor(on: .phone) < style.lineDivisor(on: .tablet))
            #expect(style.lineDivisor(on: .tablet) < style.lineDivisor(on: .television))
        }
    }

    @Test func theBandIsOffUnlessAsked() {
        #expect(SubtitleStyle().rendererOptions(on: .television) == [
            "--freetype-rel-fontsize=24", "--freetype-background-opacity=0", "--freetype-background-color=0",
        ])
        #expect(SubtitleStyle(size: .large, hasBackground: true).rendererOptions(on: .phone).contains("--freetype-background-opacity=150"))
    }

    @Test func theChoicesArePersistedAndStartAtMediumWithoutBand() {
        let defaults = makeDefaults()
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.subtitleStyle == SubtitleStyle(size: .medium, hasBackground: false))
        preferences.subtitleSize = .small
        preferences.subtitleBackground = true
        #expect(AppPreferences(defaults: defaults).subtitleStyle == SubtitleStyle(size: .small, hasBackground: true))
    }
}
