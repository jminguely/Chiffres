import SwiftUI
import ChiffresCore

/// Quiet monochrome status micro-pill with a restrained 5.5pt semantic dot.
/// Only critical/overdue alerts carry a vermilion tint so real problems stand out immediately.
struct DocumentStatusBadge: View {
    let document: Document

    var body: some View {
        let overdue = document.isOverdue()
        let label = overdue ? "Overdue (\(document.daysOverdue())d)" : document.status.displayName
        let dotColor = statusDotColor(overdue: overdue)

        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(overdue ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            overdue ? ChiffresTheme.critical.opacity(0.11) : ChiffresTheme.surfaceSubtle,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    overdue ? ChiffresTheme.critical.opacity(0.26) : ChiffresTheme.hairline,
                    lineWidth: 0.75
                )
        )
    }

    private func statusDotColor(overdue: Bool) -> Color {
        if overdue { return ChiffresTheme.critical }
        switch document.status {
        case .paid:
            return ChiffresTheme.positive
        case .validated:
            return ChiffresTheme.inkPrimary
        case .sent:
            return ChiffresTheme.inkSecondary
        case .partiallyPaid, .declined:
            return ChiffresTheme.warning
        case .draft, .expired, .cancelled:
            return ChiffresTheme.inkTertiary
        }
    }
}

struct DocumentStatusMenuContent: View {
    let document: Document
    let onMarkSent: () -> Void
    let onChangeStatus: (DocumentStatus) -> Void
    let onUnlock: () -> Void

    private var statusOptions: [DocumentStatus] {
        let available: [DocumentStatus] = document.kind == .estimate
            ? [.sent, .validated, .declined, .expired]
            : [.sent, .cancelled]

        if available.contains(document.status) {
            return available
        }
        return [document.status] + available
    }

    var body: some View {
        Section("Status") {
            ForEach(statusOptions) { status in
                Button {
                    guard status != document.status else { return }
                    if status == .sent {
                        onMarkSent()
                    } else {
                        onChangeStatus(status)
                    }
                } label: {
                    if status == document.status {
                        Label(status.displayName, systemImage: "checkmark")
                    } else {
                        Text(statusActionTitle(status))
                    }
                }
                .disabled(status == document.status || isAutomaticStatus(status))
            }
        }

        if document.isLocked || canLockCurrentStatus {
            Divider()
            Section("Editing") {
                if document.isLocked {
                    Button("Unlock for Editing…", systemImage: "lock.open", action: onUnlock)
                } else {
                    Button("Lock PDF", systemImage: "lock") {
                        if document.status == .sent {
                            onMarkSent()
                        } else {
                            onChangeStatus(document.status)
                        }
                    }
                }
            }
        }
    }

    private var canLockCurrentStatus: Bool {
        !document.isLocked && [
            DocumentStatus.sent,
            .validated,
            .partiallyPaid,
            .paid
        ].contains(document.status)
    }

    private func isAutomaticStatus(_ status: DocumentStatus) -> Bool {
        status == .partiallyPaid || status == .paid
    }

    private func statusActionTitle(_ status: DocumentStatus) -> String {
        switch status {
        case .sent:
            return "Mark as Sent (locks PDF)"
        case .validated:
            return "Mark as Validated (locks PDF)"
        case .draft:
            return "Set as Draft"
        case .declined:
            return "Mark as Declined"
        case .expired:
            return "Mark as Expired"
        case .cancelled:
            return "Cancel Invoice"
        case .partiallyPaid, .paid:
            return status.displayName
        }
    }
}

struct VoucherStatusBadge: View {
    let voucher: Voucher

    var body: some View {
        let eff = voucher.effectiveStatus
        let isRejected = eff == .rejected
        let dotColor = statusDotColor(eff)

        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 5.5, height: 5.5)
            Text(eff.displayName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isRejected ? ChiffresTheme.critical : ChiffresTheme.inkSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            isRejected ? ChiffresTheme.critical.opacity(0.11) : ChiffresTheme.surfaceSubtle,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    isRejected ? ChiffresTheme.critical.opacity(0.26) : ChiffresTheme.hairline,
                    lineWidth: 0.75
                )
        )
    }

    private func statusDotColor(_ status: VoucherStatus) -> Color {
        switch status {
        case .redeemed: return ChiffresTheme.positive
        case .issued: return ChiffresTheme.inkPrimary
        case .pending: return ChiffresTheme.warning
        case .rejected: return ChiffresTheme.critical
        case .expired: return ChiffresTheme.inkTertiary
        }
    }
}

struct KPICardView: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var icon: String = "chart.bar"
    var tint: Color = ChiffresTheme.inkSecondary
    var emphasizeAccent: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                Spacer()
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(emphasizeAccent ? tint : ChiffresTheme.inkTertiary)
            }
            Text(value)
                .font(.system(size: 22, weight: .bold).monospacedDigit())
                .foregroundStyle(emphasizeAccent ? tint : ChiffresTheme.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ChiffresTheme.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .chiffresCard(cornerRadius: 12)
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
