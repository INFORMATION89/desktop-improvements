import SwiftUI

/// Compact status pill: symbol, label and a tinted capsule.
struct StatusBadge: View {
    enum Kind {
        case ok
        case warning

        var symbol: String {
            switch self {
            case .ok: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            }
        }

        var color: Color {
            switch self {
            case .ok: return .green
            case .warning: return .orange
            }
        }
    }

    let text: String
    let kind: Kind

    var body: some View {
        HStack(spacing: Metrics.spacingXS) {
            Image(systemName: kind.symbol)
                .foregroundStyle(kind.color)
            Text(text)
                .foregroundStyle(.primary)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, Metrics.spacingS)
        .padding(.vertical, Metrics.spacingXS)
        .background(
            kind.color.opacity(Metrics.badgeTintOpacity),
            in: Capsule()
        )
        .accessibilityElement(children: .combine)
    }
}
