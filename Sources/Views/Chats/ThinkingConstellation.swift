import SwiftUI

/// Keep the animation clock local to the small glyph, independent of incoming tokens.
struct ThinkingConstellation: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    let tint: Color
    let hasReasoning: Bool

    var body: some View {
        HStack(spacing: 9) {
            Group {
                if reduceMotion || scene != .active {
                    Image(systemName: "sparkles").font(.body).foregroundStyle(tint.opacity(0.8))
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { tick in
                        let time = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.2)
                        Canvas { context, size in
                            draw(&context, size, time * .pi / 1.6)
                        }
                    }
                }
            }
            .frame(width: 46, height: 26)
            .accessibilityHidden(true)
            Text(hasReasoning ? "正在整理思绪…" : "正在构思…")
                .font(.footnote)
                .foregroundStyle(tint.opacity(0.84))
                .transaction { $0.animation = nil }
        }
        .accessibilityElement(children: .combine)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, _ phase: Double) {
        let points = (0..<5).map { index -> CGPoint in
            let x = CGFloat(index) * (size.width - 10) / 4 + 5
            let base: CGFloat = [15, 9, 16, 7, 13][index]
            let y = base + CGFloat(sin(phase + Double(index))) * 1.5
            return CGPoint(x: x, y: y)
        }
        var thread = Path()
        thread.addLines(points)
        context.stroke(thread, with: .color(tint.opacity(0.27)), lineWidth: 0.9)

        for (i, point) in points.enumerated() {
            let angle = phase - Double(i) * (2.0 * Double.pi / 5.0)
            let wave = (1.0 + cos(angle)) * 0.5
            let crest = wave * wave * wave * wave
            let radius = CGFloat(1.8 + crest * 3.1)
            let halo = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: halo), with: .color(tint.opacity(0.14 * crest)))
            var star = Path()
            star.move(to: CGPoint(x: point.x, y: point.y - radius))
            for direction in [CGPoint(x: 0.78, y: 0), CGPoint(x: 0, y: 1),
                              CGPoint(x: -0.78, y: 0), CGPoint(x: 0, y: -1)] {
                let end = CGPoint(x: point.x + direction.x * radius, y: point.y + direction.y * radius)
                star.addQuadCurve(to: end, control: point)
            }
            star.closeSubpath()
            context.fill(star, with: .color(tint.opacity(0.46 + 0.5 * crest)))
        }
    }
}
