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
    // Midnight ocean surfaces and sea-glass accents
    static let surfaceDark = Color(hex: "#09131F")
    static let drawerDark = Color(hex: "#0E1B29")
    static let cardDark = Color(hex: "#172737")
    static let cardElevated = Color(hex: "#22394B")
    static let dividerDark = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.09)

    static let champagne = Color(hex: "#87E4CF")
    static let champagneSoft = Color(hex: "#B9F7E3")
    static let champagneInk = Color(hex: "#062522")
    static let lamplight = Color(hex: "#FFD497")
    static let plumMuted = Color(hex: "#91A9CD")

    static let textPrimary = Color(hex: "#EDF7F6")
    static let textSecondary = Color(hex: "#B3C5D4")
    static let textTertiary = Color(hex: "#90A8BB")

    static let primaryGradient = LinearGradient(
        colors: [Color(hex: "#A5F5D9"), Color(hex: "#61CAD1")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandTextGradient = LinearGradient(
        colors: [Color(hex: "#D4FFF1"), Color(hex: "#87E4CF")],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let ambientCanvasGradient = LinearGradient(
        colors: [Color(hex: "#09131F"), Color(hex: "#102231"), Color(hex: "#0B1624")],
        startPoint: .top,
        endPoint: .bottom
    )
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
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 21)
                    .foregroundColor(TavoPalette.champagne)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundColor(TavoPalette.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}

struct ScalePressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.965

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: configuration.isPressed)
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
                        .stroke(Color.white.opacity(0.16), lineWidth: 0.6)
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
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(TavoPalette.cardDark)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(TavoPalette.hairline, lineWidth: 0.6)
            )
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
            .foregroundColor(isDisabled ? TavoPalette.textTertiary : (subdued ? Color(hex: "#A0CFC4") : TavoPalette.champagneInk))
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, fullWidth ? 16 : 16)
            .padding(.vertical, fullWidth ? 13 : 8)
            .background(
                Group {
                    if isDisabled {
                        TavoPalette.cardElevated
                    } else if subdued {
                        Color(hex: "#203C3D")
                    } else {
                        TavoPalette.primaryGradient
                    }
                }
            )
            .clipShape(Capsule())
        }
        .disabled(isDisabled)
        .buttonStyle(ScalePressButtonStyle())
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
                    .fill(TavoPalette.champagne.opacity(0.10))
                    .frame(width: 68, height: 68)
                Circle()
                    .stroke(TavoPalette.champagne.opacity(0.26), lineWidth: 0.8)
                    .frame(width: 68, height: 68)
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
