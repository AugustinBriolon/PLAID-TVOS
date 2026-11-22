import SwiftUI
import Testing
import UIKit
@testable import Plaid

/// The measurable part of the HIG pass (ADR 0034): contrast, control size and symbols that exist.
@MainActor
struct DesignTokenTests {
    private typealias RGB = (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)

    private func resolved(_ color: Color, contrast: UIAccessibilityContrast) -> RGB {
        let traits = UITraitCollection { $0.accessibilityContrast = contrast; $0.userInterfaceStyle = .dark }
        var value: RGB = (0, 0, 0, 0)
        UIColor(color).resolvedColor(with: traits).getRed(&value.red, green: &value.green, blue: &value.blue, alpha: &value.alpha)
        return value
    }

    private func layered(_ top: RGB, on bottom: RGB) -> RGB {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a * top.alpha + b * (1 - top.alpha) }
        return (mix(top.red, bottom.red), mix(top.green, bottom.green), mix(top.blue, bottom.blue), 1)
    }

    private func luminance(_ colour: RGB) -> CGFloat {
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(colour.red) + 0.7152 * linear(colour.green) + 0.0722 * linear(colour.blue)
    }

    private func ratio(_ ink: Color, on surface: Color, contrast: UIAccessibilityContrast = .normal) -> CGFloat {
        let canvas = resolved(Theme.Palette.canvas, contrast: contrast)
        let background = layered(resolved(surface, contrast: contrast), on: canvas)
        let foreground = layered(resolved(ink, contrast: contrast), on: background)
        let (a, b) = (luminance(foreground), luminance(background))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    @Test func everyInkReadsOnEverySurface() {
        typealias P = Theme.Palette
        let inks = ["primary": P.textPrimary, "secondary": P.textSecondary, "tertiary": P.textTertiary,
                    "danger": P.danger, "info": P.info, "rating": P.rating, "match": P.match, "glyph": P.glyphResting]
        let surfaces = ["canvas": P.canvas, "surface": P.surface, "raised": P.surfaceRaised]
        for (inkName, ink) in inks {
            for (surfaceName, surface) in surfaces {
                #expect(ratio(ink, on: surface) >= 4.5, "\(inkName) on \(surfaceName)")
            }
        }
    }

    @Test func whiteReadsOnTheBrandFill() {
        #expect(ratio(Theme.Palette.textPrimary, on: Theme.Palette.accent) >= 4.5)
    }

    @Test func increaseContrastMakesTheQuietInksStronger() {
        for ink in [Theme.Palette.textSecondary, Theme.Palette.textTertiary, Theme.Palette.glyphResting, Theme.Palette.danger] {
            #expect(ratio(ink, on: Theme.Palette.surfaceRaised, contrast: .high) > ratio(ink, on: Theme.Palette.surfaceRaised))
        }
    }

    @Test func railTargetsMeetTheDefaultSizeAndStayOutOfTheSafeArea() {
        #expect(Theme.Rail.target >= 66)
        #expect(Theme.Rail.leading >= 0)
        // The system search keyboard starts at the 80 pt margin.
        #expect(Theme.Rail.leading + Theme.Rail.target < 80)
    }

    @Test func typeTokensMeetTheCouchMinimums() {
        guard #available(tvOS 26.0, *) else { return }
        typealias T = Theme.Typography
        let context = EnvironmentValues().fontResolutionContext
        let texts = ["billboardTitle": T.billboardTitle, "pageTitle": T.pageTitle, "rowTitle": T.rowTitle, "cardTitle": T.cardTitle,
                     "body": T.body, "meta": T.meta, "caption": T.caption, "badge": T.badge, "button": T.button, "rank": T.rank]
        for (name, font) in texts {
            #expect(font.resolve(in: context).pointSize >= 23, "\(name)")
        }
        #expect(T.glyph.resolve(in: context).pointSize >= 20)
    }

    @Test func avatarChoicesHaveTheirOwnSpokenName() {
        let names = AvatarColor.allCases.map(\.title) + AvatarSymbol.allCases.map(\.title)
        let raw = AvatarColor.allCases.map(\.rawValue) + AvatarSymbol.allCases.map(\.rawValue)
        #expect(Set(names).count == names.count)
        #expect(Set(names).isDisjoint(with: raw))
    }

    @Test func everyNavigationAndAvatarSymbolExists() {
        for name in AppTab.allCases.map(\.symbol) + AvatarSymbol.allCases.map(\.rawValue) + SettingsSection.allCases.map(\.symbol) {
            #expect(UIImage(systemName: name) != nil, "\(name)")
        }
    }
}
