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
    private let foreground: Color
    private let background: Color
    private let label: String

    public init(kind: FiveStatusKind, label: String) {
        foreground = kind.foreground
        background = kind.background
        self.label = label
    }

    /// A visual accent for an existing non-decision label, not an additional business status.
    public init(accent label: String) {
        foreground = Color.five.badgeAccentFg
        background = Color.five.badgeAccentBg
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(foreground)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(label)
                .font(Font.five.badge)
                .foregroundStyle(foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, CGFloat.five.space4)
        .frame(minHeight: 26)
        .background(background, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}
