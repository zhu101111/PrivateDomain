import SwiftUI

struct ThinkingMochi: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    let tint: Color
    let hasReasoning: Bool

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if reduceMotion || scene != .active {
                    mascot(0)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { tick in
                        mascot(tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.8))
                    }
                }
            }
            .frame(width: 62, height: 43)
            .scaleEffect(0.8)
            .frame(width: 50, height: 35)
            .accessibilityHidden(true)
            Text(hasReasoning ? "把思绪揉成团…" : "唔，让我想想…")
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(tint.opacity(0.87))
                .transaction { $0.animation = nil }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(hasReasoning ? "正在整理思绪" : "正在构思")
    }

    private func mascot(_ t: Double) -> some View {
        Canvas { context, _ in
            let wave = sin(t * .pi / 1.2)
            let cream = Color(red: 0.97, green: 0.92, blue: 0.84)
            let ink = Color(red: 0.28, green: 0.20, blue: 0.24)
            let blush = Color(red: 0.98, green: 0.56, blue: 0.60)
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x-w/2, y: y-h/2, width: w, height: h))
            }
            context.fill(oval(22, 39, 28 + CGFloat(wave), 3), with: .color(tint.opacity(0.16)))
            var face = context
            face.translateBy(x: 22, y: 24 + CGFloat(wave) * 1.25)
            face.rotate(by: .degrees(7 * sin(t * .pi / 2.4)))
            face.scaleBy(x: 1 + CGFloat(wave) * 0.025, y: 1 - CGFloat(wave) * 0.04)
            for side: CGFloat in [-1, 1] {
                var ear = face
                ear.translateBy(x: side * 9, y: -11)
                ear.rotate(by: .degrees(Double(side) * (20 + 7 * wave)))
                ear.fill(oval(0, 0, 8, 15), with: .color(cream))
                ear.fill(oval(0, -1, 4, 9), with: .color(blush.opacity(0.56)))
            }
            face.fill(oval(0, 1, 35, 25), with: .color(cream))
            let blink = min(abs(t-1.4), abs(t-3.9))
            let opening = CGFloat(min(1.0, max(0.18, blink / 0.11)))
            for side: CGFloat in [-1, 1] {
                let x = side * 6 + 1
                face.fill(oval(side * 11, 3, 6, 3.6), with: .color(blush.opacity(0.65)))
                face.fill(oval(x, -1, 3.5, 5 * opening), with: .color(ink))
                if opening > 0.7 {
                    face.fill(oval(x+0.5, -2, 1.2, 1.2), with: .color(.white))
                }
                face.fill(oval(side * 8, 11.5, 8, 5), with: .color(ink.opacity(0.22)))
                face.fill(oval(side * 8, 11, 7, 5), with: .color(cream))
            }
            var mouth = Path()
            mouth.move(to: CGPoint(x: -2, y: 2))
            mouth.addQuadCurve(to: CGPoint(x: 1, y: 2), control: CGPoint(x: -0.5, y: 5))
            mouth.addQuadCurve(to: CGPoint(x: 4, y: 2), control: CGPoint(x: 2.5, y: 5))
            face.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))

            for i in 0..<3 {
                let pulse = sin(t * .pi / 0.8 - Double(i) * 1.1)
                let radius = CGFloat(3 + i * 2) + CGFloat(pulse) * 0.7
                let x = CGFloat(41 + i * 7)
                let y = CGFloat(22 - i * 7) - CGFloat(pulse)
                if i == 2 && hasReasoning {
                    var heart = context
                    heart.translateBy(x: x, y: y)
                    heart.draw(Text(Image(systemName: "heart.fill")).font(.system(size: radius + 2)).foregroundColor(blush), at: .zero)
                } else {
                    context.fill(oval(x, y, radius, radius), with: .color(tint.opacity(0.66 + pulse * 0.2)))
                }
            }
        }
    }
}
