import SwiftUI

enum Theme {
    static let background = Color(red: 0.05, green: 0.07, blue: 0.11)
    static let card = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.09)

    static let ice = Color(red: 0.42, green: 0.78, blue: 1.0)
    static let deepIce = Color(red: 0.20, green: 0.45, blue: 0.95)
    static let alert = Color(red: 1.0, green: 0.36, blue: 0.35)
    static let lift = Color(red: 0.98, green: 0.76, blue: 0.31)
    static let calm = Color.white.opacity(0.45)

    static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.07, green: 0.11, blue: 0.19), background],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Цвет по скорости: от ледяного к тревожно-красному.
    static func speedColor(_ metersPerSecond: Double) -> Color {
        let kmh = metersPerSecond * 3.6
        switch kmh {
        case ..<30: return ice
        case ..<60: return Color(red: 0.45, green: 0.9, blue: 0.75)
        case ..<85: return lift
        default: return alert
        }
    }
}

/// Единый стиль карточки-плитки.
struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
    }
}

extension View {
    func cardStyle(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}
