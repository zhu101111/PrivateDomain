import SwiftUI

extension Color {
    init(hex: String, fallback: Color = .accentColor) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else {
            self = fallback
            return
        }
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            self = fallback
            return
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }
}

enum TavoPalette {
    // Deep harbor obsidian canvas with translucent glass layering (Proposal A: Liquid Glass)
    static let surfaceDark = Color(hex: "#071018")
    static let drawerDark = Color(hex: "#0B1622")
    static let cardDark = Color(hex: "#122130")
    static let cardElevated = Color(hex: "#1B3042")
    static let dividerDark = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.11)

    // Luminous sea-glass teal & warm harbor lamplight accents
    static let champagne = Color(hex: "#7FE6CE")
    static let champagneSoft = Color(hex: "#BCFAEA")
    static let champagneInk = Color(hex: "#05221E")
    static let lamplight = Color(hex: "#FFD497")
    static let plumMuted = Color(hex: "#9BB5D9")

    static let textPrimary = Color(hex: "#F1F7F8")
    static let textSecondary = Color(hex: "#AFC4D4")
    static let textTertiary = Color(hex: "#7E97AA")

    static let primaryGradient = LinearGradient(
        colors: [Color(hex: "#A9F7DF"), Color(hex: "#5ECFC6")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandTextGradient = LinearGradient(
        colors: [Color(hex: "#DCFFF4"), Color(hex: "#7FE6CE")],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let ambientCanvasGradient = LinearGradient(
        colors: [Color(hex: "#07111B"), Color(hex: "#0C1C2B"), Color(hex: "#08131E")],
        startPoint: .top,
        endPoint: .bottom
    )

    static let glassSpecularRim = LinearGradient(
        colors: [Color.white.opacity(0.28), Color.white.opacity(0.08), Color.white.opacity(0.04)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let glassTopSheen = LinearGradient(
        colors: [Color.white.opacity(0.11), Color.clear],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Native iOS 16+ Liquid Glass floating pill/card styling: frosted material + top specular catchlight + ambient depth.
struct LiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color = Color(hex: "#122434")
    var tintOpacity: Double = 0.54
    var isLight: Bool = false
    var shadowRadius: CGFloat = 14
    var useMaterial: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        let base = content
            .background {
                ZStack {
                    if useMaterial {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(tint.opacity(tintOpacity))
                    } else {
                        shape.fill(tint.opacity(min(0.94, tintOpacity + (isLight ? 0.14 : 0.24))))
                    }
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(isLight ? 0.36 : 0.12), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                isLight ? Color.white.opacity(0.70) : Color.white.opacity(0.26),
                                isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.06)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.7
                    )
                    .allowsHitTesting(false)
            }
        if shadowRadius > 0 {
            base.shadow(color: .black.opacity(isLight ? 0.08 : 0.26), radius: shadowRadius, x: 0, y: 4)
        } else {
            base
        }
    }
}

/// Smooth luminous shimmer sweep for AI thinking and loading states, honoring Reduce Motion.
struct LiquidShimmerText: View {
    let text: String
    var baseColor: Color
    var highlightColor: Color = .white
    var font: Font = .caption.weight(.medium)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase: CGFloat = -0.65

    var body: some View {
        Text(text)
            .font(font)
            .foregroundColor(baseColor)
            .overlay {
                if !reduceMotion && scenePhase == .active {
                    GeometryReader { geo in
                        let w = max(geo.size.width, 44)
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: highlightColor.opacity(0.82), location: 0.5),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: w * 0.55)
                        .offset(x: phase * w)
                    }
                    .mask(Text(text).font(font))
                    .allowsHitTesting(false)
                    .onAppear {
                        phase = -0.65
                        withAnimation(.linear(duration: 2.1).repeatForever(autoreverses: false)) {
                            phase = 1.25
                        }
                    }
                }
            }
    }
}

/// Soft edge fade mask so scrolling content glides naturally behind floating glass bars.
struct LiquidScrollFadeMask: ViewModifier {
    var axis: Axis = .vertical
    var leadingFade: CGFloat = 14
    var trailingFade: CGFloat = 14

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geo in
                let length = max(1, axis == .vertical ? geo.size.height : geo.size.width)
                let startStop = min(0.22, leadingFade / length)
                let endStop = max(0.78, 1.0 - trailingFade / length)
                LinearGradient(
                    stops: [
                        .init(color: leadingFade > 0 ? .clear : .black, location: 0),
                        .init(color: .black, location: startStop),
                        .init(color: .black, location: endStop),
                        .init(color: trailingFade > 0 ? .clear : .black, location: 1)
                    ],
                    startPoint: axis == .vertical ? .top : .leading,
                    endPoint: axis == .vertical ? .bottom : .trailing
                )
            }
        }
    }
}

extension View {
    func liquidGlass<S: InsettableShape>(
        in shape: S,
        tint: Color = Color(hex: "#122434"),
        tintOpacity: Double = 0.54,
        isLight: Bool = false,
        shadowRadius: CGFloat = 14,
        useMaterial: Bool = true
    ) -> some View {
        modifier(LiquidGlassModifier(shape: shape, tint: tint, tintOpacity: tintOpacity, isLight: isLight, shadowRadius: shadowRadius, useMaterial: useMaterial))
    }

    func liquidScrollFade(axis: Axis = .vertical, leading: CGFloat = 14, trailing: CGFloat = 14) -> some View {
        modifier(LiquidScrollFadeMask(axis: axis, leadingFade: leading, trailingFade: trailing))
    }
}

extension ChatTheme {
    var showsHarbor: Bool {
        isBuiltIn && name == "丝绒午夜" && backgroundImageFileName == nil && mix == nil
    }

    static func hasLightFill(_ color: String) -> Bool {
        let hex = color.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard hex.count == 6 || hex.count == 8, let rgb = Int(hex.prefix(6), radix: 16) else { return false }
        let luma = 299 * (rgb >> 16) + 587 * ((rgb >> 8) & 255) + 114 * (rgb & 255)
        return luma >= 150_000
    }

    var canvasIsLight: Bool { Self.hasLightFill(backgroundHex) }
    var canvasInk: Color { canvasIsLight ? Color(hex: "#20283B") : TavoPalette.textPrimary }
    var canvasAccent: Color { Color(hex: accentHex) }
}

struct DrawerShortcut: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 21)
                    .foregroundColor(TavoPalette.champagne)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundColor(TavoPalette.textPrimary.opacity(0.88))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScalePressButtonStyle(scale: 0.94))
    }
}

struct ScalePressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.965

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: configuration.isPressed)
    }
}

struct GradientIconBadge: View {
    let systemName: String
    let colors: [Color]
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
                )
            Image(systemName: systemName)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

struct VelvetCard<Content: View>: View {
    var padding: CGFloat = 14
    var cornerRadius: CGFloat = 20
    var useMaterial: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background {
                ZStack {
                    if useMaterial {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(TavoPalette.cardDark.opacity(0.76))
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(TavoPalette.cardDark.opacity(0.90))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(TavoPalette.glassTopSheen)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(TavoPalette.glassSpecularRim, lineWidth: 0.65)
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.20), radius: 8, x: 0, y: 3)
    }
}

struct ChampagnePillButton: View {
    let title: String
    var icon: String? = nil
    var fullWidth: Bool = true
    var isDisabled: Bool = false
    var subdued: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(isDisabled ? TavoPalette.textTertiary : (subdued ? TavoPalette.champagneSoft : TavoPalette.champagneInk))
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, 18)
            .padding(.vertical, fullWidth ? 13 : 9)
            .background(
                Group {
                    if isDisabled {
                        TavoPalette.cardElevated.opacity(0.85)
                    } else if subdued {
                        TavoPalette.champagne.opacity(0.14)
                    } else {
                        TavoPalette.primaryGradient
                    }
                }
            )
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        isDisabled ? Color.white.opacity(0.08) : (subdued ? TavoPalette.champagne.opacity(0.24) : Color.white.opacity(0.32)),
                        lineWidth: 0.65
                    )
            )
            .shadow(color: isDisabled || subdued ? .clear : Color(hex: "#5ECFC6").opacity(0.22), radius: 10, x: 0, y: 4)
        }
        .disabled(isDisabled)
        .buttonStyle(ScalePressButtonStyle(scale: 0.96))
    }
}

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let subtitle: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [TavoPalette.champagne.opacity(0.18), TavoPalette.champagne.opacity(0.04)],
                            center: .center,
                            startRadius: 4,
                            endRadius: 36
                        )
                    )
                    .frame(width: 72, height: 72)
                Circle()
                    .strokeBorder(TavoPalette.glassSpecularRim, lineWidth: 0.7)
                    .frame(width: 72, height: 72)
                Image(systemName: icon)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundColor(TavoPalette.champagne)
            }
            Text(title)
                .font(.headline)
                .foregroundColor(TavoPalette.textPrimary)
            Text(subtitle)
                .font(.footnote)
                .foregroundColor(TavoPalette.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.horizontal, 28)
            if let actionTitle = actionTitle, let action = action {
                ChampagnePillButton(title: actionTitle, fullWidth: false, action: action)
                    .padding(.top, 4)
            }
        }
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
    }
}
