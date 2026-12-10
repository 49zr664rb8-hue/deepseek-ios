import SwiftUI

// MARK: - 配色（照 chat demo 来）

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum DS {
    static let blue = Color(hex: 0x4D6BFE)
    static let blueDeep = Color(hex: 0x3A56E0)
    static let ink = Color(hex: 0x1F2328)
    static let ink2 = Color(hex: 0x5B6470)
    static let ink3 = Color(hex: 0x98A1AD)
    static let line = Color(hex: 0xE8EBF0)
    static let bubble = Color(hex: 0xEFF3FF)
    static let canvas = Color(hex: 0xFFFFFF)
    static let side = Color(hex: 0xF7F8FA)
}

// MARK: - 液态玻璃（浅色）

struct GlassCard: ViewModifier {
    var radius: CGFloat = 18
    var strong: Bool = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(strong ? 0.75 : 0.55),
                                        Color.white.opacity(0.18),
                                        Color.white.opacity(0.42)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.95),
                                Color(hex: 0xD9DEE8).opacity(0.45),
                                Color.white.opacity(0.75)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color(hex: 0x1B2559).opacity(0.07), radius: 18, x: 0, y: 8)
    }
}

extension View {
    func glass(radius: CGFloat = 18, strong: Bool = false) -> some View {
        modifier(GlassCard(radius: radius, strong: strong))
    }
}

// MARK: - 背景（白底 + 极淡的蓝光）

struct LiquidBackground: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            DS.canvas

            Circle()
                .fill(DS.blue.opacity(0.10))
                .frame(width: 420, height: 420)
                .blur(radius: 110)
                .offset(x: -120 + phase * 30, y: -300)

            Circle()
                .fill(Color(hex: 0x8FA6FF).opacity(0.10))
                .frame(width: 360, height: 360)
                .blur(radius: 120)
                .offset(x: 140 - phase * 24, y: 120)

            Circle()
                .fill(Color(hex: 0xB9C6FF).opacity(0.09))
                .frame(width: 300, height: 300)
                .blur(radius: 110)
                .offset(x: -30, y: 380 - phase * 30)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 11).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }
}

// MARK: - 小组件

struct GlassButtonStyle: ButtonStyle {
    var tint: Color = DS.ink
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? Color.white : tint)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background {
                Capsule()
                    .fill(prominent ? AnyShapeStyle(DS.blue) : AnyShapeStyle(.ultraThinMaterial))
                    .overlay {
                        Capsule().strokeBorder(
                            LinearGradient(
                                colors: prominent
                                    ? [Color.white.opacity(0.35), Color.white.opacity(0.05)]
                                    : [Color.white.opacity(0.95), Color(hex: 0xD9DEE8).opacity(0.5)],
                                startPoint: .top, endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    }
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DS.ink3)
            .tracking(0.6)
            .padding(.horizontal, 4)
    }
}

/// 欢迎页的建议卡片
struct SuggestionCard: View {
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.ink)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(DS.ink3)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glass(radius: 14)
        }
        .buttonStyle(.plain)
    }
}
