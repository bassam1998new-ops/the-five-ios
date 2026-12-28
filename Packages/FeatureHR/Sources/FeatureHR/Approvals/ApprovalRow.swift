import CoreNetwork
import DesignSystem
import SwiftUI

struct ApprovalRow: View {
    let item: ApprovalItem
    let language: FiveAppLanguage
    /// Team leave mixes rows that can and cannot be decided, so it marks the first kind.
    var marksDecision = false

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            FiveRecordRow(
                copy.name(item),
                subtitle: "\(copy.kind(item)) · \(FiveLocalization.isolateLTR(item.number))",
                detail: copy.summary(item),
                leading: .initials(ManagementRecordPresentation.initials(copy.name(item))),
                showsChevron: item.id.kind != .leave && item.id.kind != .payslipQuestion
            ) {
                badge
            }
            if marksDecision, item.canDecide {
                Text(copy("list.needsYou"))
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.ink)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(
            item.id.kind == .payslipQuestion
                ? "payslip-question-row-\(item.id.id.uuidString.lowercased())"
                : "approval-row-\(item.number.lowercased())"
        )
    }

    @ViewBuilder
    private var badge: some View {
        if case let .leave(request) = item {
            FiveStatusBadge(kind: request.status.badge, label: copy.status(request.status))
        } else if case let .payslipQuestion(question) = item {
            FiveStatusBadge(
                kind: question.canReply ? .pending : .draft,
                label: copy(question.canReply ? "question.badge.open" : "question.badge.readOnly")
            )
        }
    }
}
