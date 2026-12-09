import SwiftUI
import ChiffresCore

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

struct DocumentStatusPill: View {
    let document: BillingDocument

    private var isOverdue: Bool {
        document.isOverdue()
    }

    private var label: String {
        if isOverdue { return "Overdue (\(document.daysOverdue())d)" }
        return document.status.displayName
    }

    private var dotColor: Color {
        if isOverdue { return ChiffresTheme.critical }
        switch document.status {
        case .paid, .validated: return ChiffresTheme.positive
        case .sent: return ChiffresTheme.inkSecondary
        case .partiallyPaid, .declined: return ChiffresTheme.warning
        case .draft, .expired, .cancelled: return ChiffresTheme.inkTertiary
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(isOverdue ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            isOverdue ? ChiffresTheme.critical.opacity(0.11) : ChiffresTheme.surfaceSubtle,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    isOverdue ? ChiffresTheme.critical.opacity(0.26) : ChiffresTheme.hairline,
                    lineWidth: 0.75
                )
        )
    }
}

struct IOSMetricCard: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
