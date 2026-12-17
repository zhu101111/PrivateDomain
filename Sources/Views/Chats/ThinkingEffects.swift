import SwiftUI

// Drawing functions and style catalog from Chizi's ThinkingAnimations (MIT).
// Pinned revision 9582dea9556c3437f18aa5686e8cdcf4309149d2. See ThinkingAnimations-MIT.txt.
extension ThinkingStyle {
    var key: String { String(describing: self) }
    var chineseName: String {
        switch self {
        case .figureEight: return "八字环绕"
        case .spark: return "光芒"
        case .morph: return "几何变形"
        case .hex: return "蜂巢"
        case .pendulum: return "摆锤"
        case .sunflower: return "向日葵"
        case .flip: return "翻牌"
        case .attractor: return "蝴蝶轨迹"
        case .lissajous: return "光点绕行"
        case .ripple: return "涟漪"
        case .life: return "滑翔机"
        case .rose: return "玫瑰"
        case .bars: return "音律"
        case .wave: return "波浪"
        case .helix: return "双螺旋"
        case .spirograph: return "万花尺"
        case .dotGrid: return "点阵"
        case .squares: return "方环"
        case .moire: return "摩尔纹"
        case .cube: return "立方体"
        case .snake: return "游蛇"
        }
    }
    static func resolve(_ key: String, fallback: Self) -> Self {
        allCases.first { $0.key == key } ?? fallback
    }
}

struct ThinkingEffect: View {
    @AppStorage("thinking.effect") private var choice = "random"
    @AppStorage("thinking.size") private var size = 19.0
    @AppStorage("thinking.speed") private var speed = 1.0
    @State private var randomStyle = ThinkingStyle.allCases.randomElement() ?? .spark
    let tint: Color

    var body: some View {
        if choice == "mochi" {
            ThinkingMochi(size: size, speed: speed)
        } else {
            ThinkingGlyph(style: .resolve(choice, fallback: randomStyle), tint: tint, size: size, speed: speed)
        }
    }
}

struct ThinkingGlyph: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var start = Date()
    let style: ThinkingStyle
    let tint: Color
    let size: CGFloat
    let speed: Double
    var still = false
    var sampleTime: Double? = nil

    var body: some View {
        Group {
            if reduced || phase != .active || still {
                drawing(sampleTime ?? 3)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
                    drawing(3 + max(0, tick.date.timeIntervalSince(start)) * speed)
                }
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .accessibilityHidden(true)
    }

    private func drawing(_ t: Double) -> some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 96, y: bounds.height / 96)
            style.draw(&context, t, tint)
        }
    }
}

struct ThinkingEffectSettings: View {
    @AppStorage("thinking.effect") private var choice = "random"
    @AppStorage("thinking.size") private var size = 19.0
    @AppStorage("thinking.speed") private var speed = 1.0
    @State private var sample = UUID()
    private let tint = TavoPalette.champagne

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ThinkingEffect(tint: tint).id(sample)
                Text("正在整理思绪…").font(.caption.weight(.medium))
                Spacer()
                if choice == "random" {
                    Button { sample = UUID() } label: { Image(systemName: "shuffle") }
                        .accessibilityLabel("换一个预览")
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 14).frame(height: 50)
            .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)
            List {
                Section {
                    HStack {
                        Text("大小")
                        Slider(value: $size, in: 14...30, step: 1)
                        Text("\(Int(size)) pt").monospacedDigit()
                    }
                    HStack {
                        Text("速度")
                        Slider(value: $speed, in: 0.5...2, step: 0.25)
                        Text(String(format: "%.3g×", speed)).monospacedDigit()
                    }
                } footer: {
                    Text("聊天时跟随主题颜色。开启系统「减弱动态效果」后显示静态图标。")
                }
                Section {
                    option("random", "每次随机") { Image(systemName: "shuffle") }
                    option("mochi", "圆润团子") { ThinkingMochi(size: 24, speed: speed) }
                } footer: {
                    Text("随机模式从下方 21 款中选择，每次思考期间保持同一款。")
                }
                Section("固定动效") {
                    ForEach(ThinkingStyle.allCases) { style in
                        option(style.key, style.chineseName) {
                            ThinkingGlyph(style: style, tint: tint, size: 24, speed: speed, still: true)
                        }
                    }
                }
                Section {
                    Link("ThinkingAnimations · Chizi · MIT", destination: URL(string: "https://github.com/chiziigam/thinking-animations")!)
                    Button("恢复默认") { choice = "random"; size = 19; speed = 1 }
                }
            }
        }
        .navigationTitle("思考动效")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func option<Icon: View>(_ key: String, _ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button { choice = key; sample = UUID() } label: {
            HStack(spacing: 12) {
                icon().frame(width: 30, height: 30).foregroundStyle(tint)
                Text(title).foregroundStyle(.primary)
                Spacer()
                if choice == key { Image(systemName: "checkmark").foregroundStyle(tint) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(choice == key ? .isSelected : [])
    }
}
