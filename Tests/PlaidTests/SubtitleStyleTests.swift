import CoreGraphics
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

struct SystemCaptionStyleTests {
    @Test func theSystemStyleSetsColorsOpacityAndSize() {
        let system = SubtitleStyle.System(textColor: 0xFFFF00, textOpacity: 1, backgroundColor: 0x000000,
                                          backgroundOpacity: 0.5, relativeSize: 1.5)
        let options = SubtitleStyle(size: .small, hasBackground: false, system: system).rendererOptions(on: .television)
        #expect(options == [
            "--freetype-rel-fontsize=16", "--freetype-background-opacity=128", "--freetype-background-color=0",
            "--freetype-color=16776960", "--freetype-opacity=255",
        ])
    }

    @Test func extremeSystemSizesStayReadable() {
        let tiny = SubtitleStyle.System(textColor: 0xFFFFFF, textOpacity: 1, backgroundColor: 0, backgroundOpacity: 0, relativeSize: 0.01)
        let huge = SubtitleStyle.System(textColor: 0xFFFFFF, textOpacity: 1, backgroundColor: 0, backgroundOpacity: 0, relativeSize: 9)
        #expect(SubtitleStyle(system: tiny).lineDivisor(on: .phone) == 40)
        #expect(SubtitleStyle(system: huge).lineDivisor(on: .phone) == 10)
    }

    @Test func greyAndRGBColorsBecomeHex() {
        #expect(SystemCaptionStyle.rgb(CGColor(gray: 1, alpha: 1)) == 0xFFFFFF)
        #expect(SystemCaptionStyle.rgb(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)) == 0xFF0000)
    }

    @Test @MainActor func theSystemStyleIsOffUntilChosen() {
        let defaults = UserDefaults(suiteName: "tests.captions.\(UUID().uuidString)")!
        let preferences = AppPreferences(defaults: defaults)
        #expect(!preferences.useSystemCaptions && SystemCaptionStyle.resolved(preferences).system == nil)
        preferences.useSystemCaptions = true
        #expect(SystemCaptionStyle.resolved(AppPreferences(defaults: defaults)).system != nil)
    }
}
