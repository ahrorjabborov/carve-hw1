import SwiftUI

/// Плитка «иконка + подпись + крупное число + единица измерения».
struct StatTile: View {
    var icon: String
    var title: String
    var value: String
    var unit: String
    var tint: Color = Theme.ice

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.calm)
                    .textCase(.uppercase)
                    .tracking(0.6)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.calm)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 14)
    }
}

/// Компактная строка «подпись — значение» для списков и деталей.
struct StatRow: View {
    var title: String
    var value: String
    var tint: Color = .white

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(Theme.calm)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(tint)
                .monospacedDigit()
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

/// Статус записи: спуск / подъём / пауза + качество GPS.
struct StatusPill: View {
    var phase: SessionRecorder.Phase
    var hasSignal: Bool
    var accuracy: Double?

    private var label: String {
        switch phase {
        case .descending: "Спуск"
        case .lift: "Подъём"
        case .resting: "Стоим"
        case .idle: "Готов"
        }
    }

    private var icon: String {
        switch phase {
        case .descending: "figure.skiing.downhill"
        case .lift: "tram.fill"
        case .resting: "pause.circle.fill"
        case .idle: "location.fill"
        }
    }

    private var tint: Color {
        switch phase {
        case .descending: Theme.ice
        case .lift: Theme.lift
        case .resting, .idle: Theme.calm
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
            Text(label)
                .font(.system(size: 14, weight: .semibold))

            Divider().frame(height: 12).overlay(Theme.stroke)

            HStack(spacing: 5) {
                Circle()
                    .fill(hasSignal ? Color.green : Theme.alert)
                    .frame(width: 7, height: 7)
                Text(signalText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.calm)
                    .monospacedDigit()
            }
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
    }

    private var signalText: String {
        guard hasSignal, let accuracy else { return "нет GPS" }
        return "±\(Int(accuracy)) м"
    }
}
