import SwiftUI

// MARK: - 配色

enum DS {
    static let blue = Color(red: 0.30, green: 0.42, blue: 0.99)
    static let blueDeep = Color(red: 0.16, green: 0.24, blue: 0.72)
    static let violet = Color(red: 0.45, green: 0.30, blue: 0.92)
    static let cyan = Color(red: 0.28, green: 0.72, blue: 0.95)
    static let ink = Color.white
    static let inkSoft = Color.white.opacity(0.66)
    static let inkFaint = Color.white.opacity(0.42)
}

// MARK: - 液态玻璃

struct GlassCard: ViewModifier {
    var radius: CGFloat = 24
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
                                        Color.white.opacity(strong ? 0.22 : 0.14),
                                        Color.white.opacity(0.04),
                                        Color.white.opacity(0.10)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .blendMode(.overlay)
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.08), Color.white.opacity(0.30)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(0.28), radius: 24, x: 0, y: 12)
    }
}

extension View {
    func glass(radius: CGFloat = 24, strong: Bool = false) -> some View {
        modifier(GlassCard(radius: radius, strong: strong))
    }
}

// MARK: - 背景

struct LiquidBackground: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.07, blue: 0.13),
                    Color(red: 0.09, green: 0.10, blue: 0.20),
                    Color(red: 0.05, green: 0.06, blue: 0.11)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // 几团缓慢流动的光，玻璃后面才有东西可以透
            Circle()
                .fill(DS.blue.opacity(0.55))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -110 + phase * 40, y: -240 + phase * 30)

            Circle()
                .fill(DS.violet.opacity(0.45))
                .frame(width: 300, height: 300)
                .blur(radius: 100)
                .offset(x: 130 - phase * 30, y: 40 + phase * 50)

            Circle()
                .fill(DS.cyan.opacity(0.28))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: -40, y: 300 - phase * 40)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }
}

// MARK: - 小组件

struct GlassButtonStyle: ButtonStyle {
    var tint: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background {
                Capsule().fill(.ultraThinMaterial)
                    .overlay {
                        Capsule().strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                    }
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DS.inkFaint)
            .textCase(.uppercase)
            .tracking(0.8)
            .padding(.horizontal, 4)
    }
}
