import SwiftUI

public enum FiveStatusKind: String, CaseIterable, Sendable {
    case pending
    case approved
    case rejected
    case overdue
    case draft

    public var usesDotAndLabel: Bool {
        true
    }

    public var dotAssetName: String {
        foregroundAssetName
    }

    public var foregroundAssetName: String {
        switch self {
        case .pending:
            "badgePendingFg"
        case .approved:
            "badgeApprovedFg"
        case .rejected:
            "badgeRejectedFg"
        case .overdue:
            "badgeOverdueFg"
        case .draft:
            "badgeDraftFg"
        }
    }

    public var backgroundAssetName: String {
        switch self {
        case .pending:
            "badgePendingBg"
        case .approved:
            "badgeApprovedBg"
        case .rejected:
            "badgeRejectedBg"
        case .overdue:
            "badgeOverdueBg"
        case .draft:
            "badgeDraftBg"
        }
    }

    public var foreground: Color {
        Color.five.asset(foregroundAssetName)
    }

    public var background: Color {
        Color.five.asset(backgroundAssetName)
    }

    public func defaultLabel(arabic: Bool) -> String {
        switch (self, arabic) {
        case (.pending, false):
            "Pending"
        case (.approved, false):
            "Approved"
        case (.rejected, false):
            "Rejected"
        case (.overdue, false):
            "Overdue"
        case (.draft, false):
            "Draft"
        case (.pending, true):
            "قيد الانتظار"
        case (.approved, true):
            "موافق عليه"
        case (.rejected, true):
            "مرفوض"
        case (.overdue, true):
            "متأخر"
        case (.draft, true):
            "مسودة"
        }
    }
}

public struct FiveStatusBadge: View {
    private let kind: FiveStatusKind
    private let label: String

    public init(kind: FiveStatusKind, label: String) {
        self.kind = kind
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(kind.foreground)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(label)
                .font(Font.five.badge)
                .foregroundStyle(kind.foreground)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(kind.background, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}
