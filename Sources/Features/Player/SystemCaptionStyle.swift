import CoreGraphics
import MediaAccessibility

/// Reads the caption style the viewer set in Réglages > Accessibilité > Sous-titres et sous-titrage.
enum SystemCaptionStyle {
    /// The style the player draws with: Plaid's, or the system's when the viewer chose it.
    @MainActor static func resolved(_ preferences: AppPreferences = .shared) -> SubtitleStyle {
        var style = preferences.subtitleStyle
        if preferences.useSystemCaptions { style.system = current() }
        return style
    }

    static func current() -> SubtitleStyle.System {
        let domain = MACaptionAppearanceDomain.user
        return SubtitleStyle.System(
            textColor: rgb(MACaptionAppearanceCopyForegroundColor(domain, nil).takeRetainedValue()),
            textOpacity: Double(MACaptionAppearanceGetForegroundOpacity(domain, nil)),
            backgroundColor: rgb(MACaptionAppearanceCopyBackgroundColor(domain, nil).takeRetainedValue()),
            backgroundOpacity: Double(MACaptionAppearanceGetBackgroundOpacity(domain, nil)),
            relativeSize: Double(MACaptionAppearanceGetRelativeCharacterSize(domain, nil))
        )
    }

    /// 0xRRGGBB from any colour space; grey and RGB are the ones the system uses.
    static func rgb(_ color: CGColor) -> Int {
        let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? color
        let parts = srgb.components ?? [1, 1, 1]
        let (r, g, b) = parts.count >= 3 ? (parts[0], parts[1], parts[2]) : (parts[0], parts[0], parts[0])
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}
