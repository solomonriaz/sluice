import SwiftUI

enum SluiceTheme {
    // Braun / Dieter Rams industrial palette
    static let kilnAmber = Color(hex: "#F97316")
    static let kilnAmberSoft = Color(hex: "#FB923C")
    static let brushedSlate = Color(hex: "#94A3B8")

    static let canvas = Color(hex: "#0F1114")
    static let surface = Color(hex: "#16191D")
    static let elevated = Color(hex: "#1D2026")
    static let recessed = Color(hex: "#0A0B0D")

    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.16)
    static let textPrimary = Color(hex: "#F1F5F9")
    static let textSecondary = Color(hex: "#94A3B8")
    static let textTertiary = Color(hex: "#64748B")

    static let success = Color(hex: "#22C55E")
    static let caution = Color(hex: "#F59E0B")
    static let danger = Color(hex: "#EF4444")
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b, a: Double
        switch cleaned.count {
        case 8:
            r = Double((value >> 24) & 0xFF) / 255.0
            g = Double((value >> 16) & 0xFF) / 255.0
            b = Double((value >> 8) & 0xFF) / 255.0
            a = Double(value & 0xFF) / 255.0
        case 6:
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
            a = 1.0
        default:
            r = 0.98; g = 0.45; b = 0.09; a = 1.0
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    init(rgba: RGBAColor) {
        self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }
}

struct BraunPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = 12
    var background: Color = SluiceTheme.surface
    var highlighted: Bool = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        highlighted ? SluiceTheme.kilnAmber.opacity(0.65) : SluiceTheme.hairline,
                        lineWidth: highlighted ? 1.0 : 0.5
                    )
            )
    }
}

extension View {
    func braunPanel(
        cornerRadius: CGFloat = 12,
        background: Color = SluiceTheme.surface,
        highlighted: Bool = false
    ) -> some View {
        modifier(BraunPanelModifier(cornerRadius: cornerRadius, background: background, highlighted: highlighted))
    }
}

struct SignalPill: View {
    let text: String
    var color: Color = SluiceTheme.brushedSlate
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(color.opacity(0.13))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(color.opacity(0.28), lineWidth: 0.5)
        )
    }
}

struct SafetyBadge: View {
    let assessment: SafetyAssessment

    var body: some View {
        let color: Color
        switch assessment.level {
        case .safe: color = SluiceTheme.success
        case .caution: color = SluiceTheme.caution
        case .blocked: color = SluiceTheme.danger
        }
        return SignalPill(text: assessment.level.displayName.uppercased(), color: color, systemImage: assessment.level.symbolName)
    }
}
