import SwiftUI

struct ThinkingMochi: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 19

    var body: some View {
        Group {
            if reduceMotion || scene != .active {
                face(0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { tick in
                    face(tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.6))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func face(_ time: Double) -> some View {
        Canvas { ctx, bounds in
            let wave = CGFloat(sin(time * .pi / 1.8))
            let unit = bounds.width / 20
            ctx.scaleBy(x: unit, y: unit)
            ctx.translateBy(x: 10, y: 10 + wave * 0.7)
            ctx.scaleBy(x: 1 + wave * 0.03, y: 1 - wave * 0.05)
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x-w/2, y: y-h/2, width: w, height: h))
            }
            let ink = Color(red: 0.29, green: 0.19, blue: 0.22)
            let bun = oval(0, 0, 18, 15.5)
            ctx.fill(bun, with: .color(Color(red: 0.98, green: 0.92, blue: 0.84)))
            ctx.stroke(bun, with: .color(ink.opacity(0.35)), lineWidth: 0.6)
            let blink = max(0.22, min(1, abs(time - 2.1) / 0.13))
            for side: CGFloat in [-1, 1] {
                ctx.fill(oval(side * 5.6, 1.4, 3.3, 2), with: .color(.pink.opacity(0.35)))
                ctx.fill(oval(side * 3.2, -0.8, 1.9, CGFloat(blink) * 2.9), with: .color(ink))
            }
            var smile = Path()
            smile.move(to: CGPoint(x: -1.25, y: 1.1))
            smile.addQuadCurve(to: CGPoint(x: 1.25, y: 1.1), control: CGPoint(x: 0, y: 3.4))
            ctx.stroke(smile, with: .color(ink), style: StrokeStyle(lineWidth: 0.95, lineCap: .round))
        }
    }
}
