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
    static let surfaceDark = Color(hex: "#121215")
    static let drawerDark = Color(hex: "#17171B")
    static let cardDark = Color(hex: "#212127")
    static let dividerDark = Color.white.opacity(0.08)
    static let primaryGradient = LinearGradient(
        colors: [Color(hex: "#7C3AED"), Color(hex: "#A855F7"), Color(hex: "#F59E0B")],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let brandTextGradient = LinearGradient(
        colors: [Color(hex: "#818CF8"), Color(hex: "#C084FC"), Color(hex: "#F59E0B")],
        startPoint: .leading,
        endPoint: .trailing
    )
}

struct ScalePressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.965

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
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
            Image(systemName: systemName)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: colors.first?.opacity(0.28) ?? .clear, radius: 5, x: 0, y: 2)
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
            GradientIconBadge(
                systemName: icon,
                colors: [Color(hex: "#7C3AED"), Color(hex: "#F59E0B")],
                size: 54
            )
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let actionTitle = actionTitle, let action = action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(TavoPalette.primaryGradient)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(ScalePressButtonStyle())
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
    }
}
