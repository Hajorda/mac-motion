import MotionCore
import SwiftUI

enum Theme {
    static let moving = Color(red: 0.20, green: 0.52, blue: 0.93)
    static let still = Color(red: 0.16, green: 0.72, blue: 0.60)
    static let idle = Color.secondary

    static func color(_ state: MotionState?) -> Color {
        switch state {
        case .moving: moving
        case .still: still
        case nil: idle
        }
    }
}

struct Card: ViewModifier {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(hovering ? 0.065 : 0.04), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(hovering ? 0.12 : 0.06)))
            .offset(y: hovering && !reduceMotion ? -1 : 0)
            .animation(.easeOut(duration: 0.18), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Fades and lifts content in, one item after another.
struct Appear: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .onAppear {
                withAnimation(.spring(duration: 0.5, bounce: 0.2).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

extension View {
    func card() -> some View { modifier(Card()) }
    func appear(_ index: Int) -> some View { modifier(Appear(index: index)) }
}

struct PressStyle: ButtonStyle {
    var tint = Color.primary
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, tint: tint, filled: filled)
    }

    private struct PressBody: View {
        let configuration: Configuration
        let tint: Color
        let filled: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(filled ? Color.white : tint)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(filled ? tint.opacity(hovering ? 0.9 : 1) : tint.opacity(hovering ? 0.13 : 0.07),
                            in: Capsule())
                .scaleEffect(configuration.isPressed ? 0.95 : hovering ? 1.03 : 1)
                .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .contentShape(Capsule())
                .onHover { hovering = $0 }
        }
    }
}
