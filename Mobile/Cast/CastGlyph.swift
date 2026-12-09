import SwiftUI

/// The cast button's glyph: a screen with signal arcs from its lower left corner, the shape viewers know from video
/// apps. Drawn here (SF Symbols has none); filled while the film plays on another screen.
struct CastGlyph: View {
    var isActive = false

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 24
            let line = StrokeStyle(lineWidth: 2 * unit, lineCap: .round, lineJoin: .round)
            // The screen: open at its lower left, where the arcs are.
            var screen = Path()
            screen.move(to: CGPoint(x: 2 * unit, y: 9 * unit))
            screen.addLine(to: CGPoint(x: 2 * unit, y: 6 * unit))
            screen.addQuadCurve(to: CGPoint(x: 4 * unit, y: 4 * unit), control: CGPoint(x: 2 * unit, y: 4 * unit))
            screen.addLine(to: CGPoint(x: 20 * unit, y: 4 * unit))
            screen.addQuadCurve(to: CGPoint(x: 22 * unit, y: 6 * unit), control: CGPoint(x: 22 * unit, y: 4 * unit))
            screen.addLine(to: CGPoint(x: 22 * unit, y: 18 * unit))
            screen.addQuadCurve(to: CGPoint(x: 20 * unit, y: 20 * unit), control: CGPoint(x: 22 * unit, y: 20 * unit))
            screen.addLine(to: CGPoint(x: 13 * unit, y: 20 * unit))
            context.stroke(screen, with: .foreground, style: line)
            // Signal: a dot and two arcs centred on the lower left corner.
            let corner = CGPoint(x: 2 * unit, y: 20 * unit)
            for radius in [5.0, 9.0] {
                var arc = Path()
                arc.addArc(center: corner, radius: radius * unit, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
                context.stroke(arc, with: .foreground, style: line)
            }
            context.fill(Path(ellipseIn: CGRect(x: corner.x, y: corner.y - 2.4 * unit, width: 2.4 * unit, height: 2.4 * unit)), with: .foreground)
            // Playing elsewhere: the screen fills, leaving the arcs' corner clear.
            if isActive {
                var fill = Path()
                fill.addRoundedRect(in: CGRect(x: 6 * unit, y: 7 * unit, width: 13 * unit, height: 10 * unit), cornerSize: CGSize(width: unit, height: unit))
                context.fill(fill, with: .foreground)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: 24) {
        CastGlyph().frame(width: 24, height: 24)
        CastGlyph(isActive: true).frame(width: 24, height: 24)
    }
    .padding()
    .foregroundStyle(.white)
    .background(.black)
}
