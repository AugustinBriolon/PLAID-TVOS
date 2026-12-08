import SwiftUI

/// Design tokens. See DESIGN.md for the rationale behind each value.
enum Theme {
    enum Palette {
        /// Behind studio and network logos: many are black on transparent, so they need a light tile.
        static let brandTile = Color(white: 0.93)
        static let canvas = Color(red: 20 / 255, green: 20 / 255, blue: 20 / 255)
        static let surface = Color.white.opacity(0.08)
        static let surfaceRaised = Color.white.opacity(0.16)
        static let secondaryButton = Color(white: 0.42).opacity(0.55)
        /// Brand red: a fill, a progress track or the logo. As ink it fails contrast on the dark surfaces (ADR 0034).
        static let accent = Color(red: 229 / 255, green: 9 / 255, blue: 20 / 255)
        /// Red ink for errors and destructive rows: at least 4.5:1 on every surface.
        static let danger = adaptive(
            UIColor(red: 1, green: 130 / 255, blue: 122 / 255, alpha: 1),
            increasedContrast: UIColor(red: 1, green: 185 / 255, blue: 180 / 255, alpha: 1)
        )
        static let textPrimary = Color.white
        static let textSecondary = adaptive(UIColor(white: 1, alpha: 0.72), increasedContrast: UIColor(white: 1, alpha: 0.9))
        static let textTertiary = adaptive(UIColor(white: 1, alpha: 0.57), increasedContrast: UIColor(white: 1, alpha: 0.8))
        /// A navigation glyph at rest, over artwork.
        static let glyphResting = adaptive(UIColor(white: 1, alpha: 0.8), increasedContrast: .white)
        static let rating = Color(red: 245 / 255, green: 197 / 255, blue: 24 / 255)
        static let match = Color(red: 70 / 255, green: 211 / 255, blue: 105 / 255)
        static let focusRing = Color.white
        /// Live status and current values (sync in progress, selected option, "Retour" hint).
        static let info = Color.cyan
        static let track = Color.white.opacity(0.3)
        /// Dynamic range of a source (resolution tile tint): Dolby Vision violet, HDR amber, as on disc boxes and in
        /// the Apple TV app. Ink and tint at once, both pass 4.5:1 on the dark surfaces.
        static let dolbyVision = Color(red: 190 / 255, green: 160 / 255, blue: 1)
        static let hdr = Color(red: 1, green: 196 / 255, blue: 110 / 255)
        /// Caution ink (camera recording, unsupported codec): orange, kept apart from the red of errors.
        static let warning = adaptive(
            UIColor(red: 1, green: 170 / 255, blue: 90 / 255, alpha: 1),
            increasedContrast: UIColor(red: 1, green: 205 / 255, blue: 150 / 255, alpha: 1)
        )

        /// A colour that follows the system's Increase Contrast setting.
        private static func adaptive(_ normal: UIColor, increasedContrast: UIColor) -> Color {
            Color(uiColor: UIColor { $0.accessibilityContrast == .high ? increasedContrast : normal })
        }
    }

    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 40
        static let xxl: CGFloat = 64
        /// Horizontal gutter inside the tvOS safe area.
        static let gutter: CGFloat = 48
        static let cardGap: CGFloat = 24
    }

    enum Radius {
        static let card: CGFloat = 14
        static let button: CGFloat = 12
        static let badge: CGFloat = 6
        /// Large surfaces: panels, section cards, hero banners.
        static let panel: CGFloat = 20
    }

    /// Apple TV elevation and depth tokens.
    enum Shadow {
        /// Broad ambient diffusion representing the card/button lifting off the canvas plane toward the viewer.
        static let ambientRadius: CGFloat = 26
        static let ambientY: CGFloat = 12

        /// Directional contact shadow anchoring the control against directional overhead living-room lighting.
        static let contactRadius: CGFloat = 8
        static let contactY: CGFloat = 4

        /// Compressed shadow geometry during remote click actuation.
        static let pressedAmbientRadius: CGFloat = 14
        static let pressedAmbientY: CGFloat = 6
        static let pressedContactRadius: CGFloat = 4
        static let pressedContactY: CGFloat = 2
    }

    /// Gradients for contrast and specular illumination.
    enum Gradients {
        /// Non-linear progressive scrim gradient that prevents OLED dark-room color banding.
        static let cardScrim = LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black.opacity(0.18), location: 0.45),
                .init(color: .black.opacity(0.55), location: 0.72),
                .init(color: .black.opacity(0.88), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        /// Specular top-edge sheen reflecting virtual living-room lighting across focused surfaces.
        static let specularSheen = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.20), location: 0.0),
                .init(color: Color.white.opacity(0.04), location: 0.25),
                .init(color: Color.clear, location: 0.5)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    enum Typography {
        static let billboardTitle = Font.system(size: 64, weight: .black)
        static let pageTitle = Font.system(size: 48, weight: .bold)
        static let rowTitle = Font.system(size: 30, weight: .bold)
        static let cardTitle = Font.system(size: 25, weight: .semibold)
        static let body = Font.system(size: 24)
        static let meta = Font.system(size: 24, weight: .medium).monospacedDigit()
        /// 23 pt is the smallest size that stays readable from the couch.
        static let caption = Font.system(size: 23, weight: .medium)
        static let badge = Font.system(size: 23, weight: .heavy)
        /// Second line of a source's resolution tile ("Dolby Vision").
        static let tileCaption = Font.system(size: 19, weight: .semibold)
        /// Raw release names, kept monospaced so scene tokens stay legible.
        static let rawName = Font.system(size: 21, weight: .medium, design: .monospaced)
        /// 20 pt is the smallest glyph that still reads from the couch (ADR 0034).
        static let glyph = Font.system(size: 20, weight: .bold)
        static let button = Font.system(size: 24, weight: .bold)
        static let rank = Font.system(size: 200, weight: .black)
        /// Tracking for `pageTitle` and `billboardTitle`: large text reads loose at the default spacing.
        static let displayTracking: CGFloat = -0.8
    }

    enum Card {
        static let posterSize = CGSize(width: 220, height: 330)
        static let landscapeSize = CGSize(width: 400, height: 225)
        static let episodeSize = CGSize(width: 360, height: 202)
        static let brandHubSize = CGSize(width: 260, height: 116)
        /// A streaming platform's official icon, shown whole with its name below.
        static let platformIconSide: CGFloat = 150
        static let sagaSize = CGSize(width: 380, height: 214)
        /// A title already seen fades back so the unseen ones stand out (ADR 0080).
        static let seenOpacity: Double = 0.35

        /// Longest side, in pixels, a poster card is decoded at. Cards and the home prefetch share it:
        /// with two different values they miss each other's cache entry and every poster downloads twice.
        @MainActor static var posterPixel: CGFloat {
            #if os(tvOS)
            posterSize.height * Theme.pixelScale
            #else
            UIDevice.current.userInterfaceIdiom == .pad ? 600 : 400
            #endif
        }
    }

    /// Pixels per point of the current output (2 on a 4K Apple TV, 1 on 1080p).
    @MainActor static var pixelScale: CGFloat { UIScreen.main.scale }

    /// Apple TV fluid spring motion: critically damped for focus shifts (zero overshoot, velocity-preserving
    /// across rapid remote swipes) and high-stiffness tactile spring for remote clickpad actuation.
    enum Motion {
        static let focusScale: CGFloat = 1.08
        /// Full-width rows: 1.08 on a 1700 pt row would push it into the screen margins.
        static let rowFocusScale: CGFloat = 1.02
        /// Critically-damped interactive spring: immediate response, zero bounce, smooth momentum handoff.
        static let focus = Animation.spring(duration: 0.22, bounce: 0)
        /// Tactile clickpad depression spring matching physical remote button actuation.
        static let press = Animation.snappy(duration: 0.14, extraBounce: 0)
        /// Content transitions and dynamic backdrop cross-fades.
        static let fade = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)
        /// Navigation rail and slide-over panels.
        static let panel = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.22)
        /// Transport HUD overlay entrance: smooth Apple tvOS critically-damped spring (settles cleanly into safe area).
        static let overlayEntrance = Animation.spring(duration: 0.28, bounce: 0)
        /// Transport HUD overlay exit: rapid dismissal (clears the picture out of the viewer's way).
        static let overlayExit = Animation.spring(duration: 0.20, bounce: 0)
        static let pressScale: CGFloat = 0.96
        /// Delay between the chunks of a staged entrance (logo, meta, actions).
        static let stagger: Double = 0.06
        static let entranceOffset: CGFloat = 12

        /// Scale of a focusable control. On tvOS only the focused element can be clicked, so the press
        /// dip is applied on top of the focus scale (a first version only dipped unfocused controls,
        /// which never happens: nothing reacted to a click).
        static func scale(focused: Bool, pressed: Bool, focusScale: CGFloat = Motion.focusScale, reduceMotion: Bool) -> CGFloat {
            if reduceMotion { return 1 }
            return (focused ? focusScale : 1) * (pressed ? pressScale : 1)
        }
    }

    /// The Apple TV navigation rail (ADR 0034).
    enum Rail {
        /// The HIG's default tvOS control size.
        static let target: CGFloat = 66
        static let glyph: CGFloat = 30
        static let avatar: CGFloat = 40
        /// The rail must end before the 80 pt safe margin, where the system search keyboard starts:
        /// overlapping it, "down" from the keyboard would land on an icon instead of the results.
        static let leading: CGFloat = 80 - target - 1
    }

    enum Layout {
        static let billboardHeight: CGFloat = 760
        /// Hero backdrops are one screen tall whatever the hero holds (tvOS is always 1920x1080 pt).
        static let backdropHeight: CGFloat = 1080
        /// Shorter than the billboard, so the first row of films shows under it.
        static let sagaHeroHeight: CGFloat = 560
        static let synopsisWidth: CGFloat = 900
        /// A disc around `Typography.glyph`.
        static let glyphDisc: CGFloat = 36
        static let logoSize = CGSize(width: 620, height: 200)
    }
}
