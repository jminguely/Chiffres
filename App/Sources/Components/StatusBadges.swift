import SwiftUI
import ChiffresCore

struct DocumentStatusBadge: View {
    let document: Document

    var body: some View {
        let overdue = document.isOverdue()
        let label = overdue ? "Overdue (\(document.daysOverdue())d)" : document.status.displayName
        let color = badgeColor(overdue: overdue)

        Text(label)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private func badgeColor(overdue: Bool) -> Color {
        if overdue { return .red }
        switch document.status {
        case .draft: return .secondary
        case .sent: return .blue
        case .validated: return .purple
        case .declined: return .orange
        case .expired: return .gray
        case .partiallyPaid: return .orange
        case .paid: return .green
        case .cancelled: return .gray
        }
    }
}

struct VoucherStatusBadge: View {
    let voucher: Voucher

    var body: some View {
        let eff = voucher.effectiveStatus
        let color = badgeColor(eff)
        Text(eff.displayName)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private func badgeColor(_ status: VoucherStatus) -> Color {
        switch status {
        case .pending: return .orange
        case .issued: return .blue
        case .redeemed: return .green
        case .rejected: return .red
        case .expired: return .gray
        }
    }
}

struct KPICardView: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var icon: String = "chart.bar"
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Image(systemName: icon)
                    .font(.callout)
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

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
