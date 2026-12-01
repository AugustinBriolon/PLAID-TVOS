import SwiftUI

/// The bottom band of the picture at real size: a sample line exactly as large as the player draws it full screen.
/// A scaled-down picture was tried first and could not be read from a couch.
struct SubtitlePreview: View {
    let style: SubtitleStyle
    let screen: SubtitleStyle.Screen

    /// Height of a full-screen 16:9 picture here: the screen's short side (a phone plays films sideways).
    private var pictureHeight: CGFloat {
        let bounds = UIScreen.main.bounds
        return min(bounds.width, bounds.height)
    }

    private var lineHeight: CGFloat { pictureHeight / CGFloat(style.lineDivisor(on: screen)) }

    var body: some View {
        Text("Voici vos sous-titres.")
            // libVLC's size is the line height; the glyphs take about four fifths of it.
            .font(.system(size: lineHeight * 0.8))
            .foregroundStyle(style.system.map { Self.color($0.textColor).opacity($0.textOpacity) } ?? Theme.Palette.textPrimary)
            .shadow(color: .black, radius: 1, y: 1)
            .padding(.horizontal, lineHeight * 0.3)
            .background(Self.color(style.system?.backgroundColor ?? 0).opacity(Double(style.backgroundOpacity) / 255))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.l)
            // A light picture: the case the dark band exists for.
            .background(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.4)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(style.system != nil ? "Aperçu des sous-titres : style du système"
                : "Aperçu des sous-titres : taille \(style.size.title.lowercased()), \(style.hasBackground ? "avec" : "sans") fond")
    }

    private static func color(_ rgb: Int) -> Color {
        Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}
