import SwiftUI

struct ThinkingMochi: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    var size: CGFloat = 19
    var speed: Double = 1
    @State private var start = Date()

    // The approved loop has 80 transparent frames, 40 milliseconds each.
    static let frames: [CGImage] = {
        guard let url = Bundle.main.url(forResource: "ThinkingMochiFrames", withExtension: "png"),
              let sheet = UIImage(contentsOfFile: url.path)?.cgImage,
              sheet.width == 960, sheet.height == 768 else { return [] }
        return (0..<80).compactMap { i in
            sheet.cropping(to: CGRect(x: (i % 10) * 96, y: (i / 10) * 96, width: 96, height: 96))
        }
    }()

    static func index(at elapsed: TimeInterval) -> Int {
        Int(max(0, elapsed) * 25) % 80
    }

    var body: some View {
        Group {
            if reduceMotion || scene != .active {
                frameImage(0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / (25 * speed))) { tick in
                    frameImage(Self.index(at: tick.date.timeIntervalSince(start) * speed))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func frameImage(_ index: Int) -> some View {
        if Self.frames.indices.contains(index) {
            Image(decorative: Self.frames[index], scale: 1)
                .resizable().interpolation(.high)
        } else {
            Image(systemName: "ellipsis")
        }
    }
}
