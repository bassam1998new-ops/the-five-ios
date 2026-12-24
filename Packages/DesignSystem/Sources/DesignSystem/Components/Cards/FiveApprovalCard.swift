import SwiftUI

public struct FiveApprovalCard: View {
    private let name: String
    private let type: String
    private let duration: String
    private let status: FiveStatusKind
    private let statusLabel: String
    private let dateRange: String
    private let balance: String
    private let showsDecision: Bool
    private let approveTitle: String
    private let rejectTitle: String
    private let approveActionName: String
    private let rejectActionName: String
    private let onApprove: () -> Void
    private let onReject: () -> Void

    public init(
        name: String,
        type: String,
        duration: String,
        status: FiveStatusKind,
        statusLabel: String,
        dateRange: String,
        balance: String,
        showsDecision: Bool = true,
        approveTitle: String = "Approve",
        rejectTitle: String = "Reject",
        approveActionName: String = FiveApprovalAccessibility.approveActionName,
        rejectActionName: String = FiveApprovalAccessibility.rejectActionName,
        onApprove: @escaping () -> Void = {},
        onReject: @escaping () -> Void = {}
    ) {
        self.name = name
        self.type = type
        self.duration = duration
        self.status = status
        self.statusLabel = statusLabel
        self.dateRange = dateRange
        self.balance = balance
        self.showsDecision = showsDecision
        self.approveTitle = approveTitle
        self.rejectTitle = rejectTitle
        self.approveActionName = approveActionName
        self.rejectActionName = rejectActionName
        self.onApprove = onApprove
        self.onReject = onReject
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            HStack(alignment: .center, spacing: CGFloat.five.space12) {
                FiveAvatar(initials: initials, size: .medium)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                    Text("\(type) · \(duration)")
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                Spacer(minLength: CGFloat.five.space8)
                FiveStatusBadge(kind: status, label: statusLabel)
            }
            Text(dateRange)
                .font(Font.five.numbers(Font.five.body))
                .foregroundStyle(Color.five.ink)
            Text(balance)
                .font(Font.five.numbers(Font.five.secondary))
                .foregroundStyle(Color.five.inkSecondary)
            if showsDecision {
                FiveDecisionRow(
                    approveTitle: approveTitle,
                    rejectTitle: rejectTitle,
                    onApprove: onApprove,
                    onReject: onReject
                )
            }
        }
        .padding(CGFloat.five.cardPadding)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
        .fiveElevation(.card)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            FiveApprovalAccessibility.combinedLabel(
                name: name,
                type: type,
                duration: duration,
                status: statusLabel
            )
        )
        .accessibilityValue("\(dateRange), \(balance)")
        .accessibilityActions {
            if showsDecision {
                Button(approveActionName, action: onApprove)
                Button(rejectActionName, action: onReject)
            }
        }
    }

    private var initials: String {
        let parts = name.split(separator: " ")
        let letters = parts.prefix(2).compactMap(\.first)
        return String(letters)
    }
}
