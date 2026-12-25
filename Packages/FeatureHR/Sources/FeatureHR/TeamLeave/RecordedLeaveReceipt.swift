import CoreNetwork
import DesignSystem
import SwiftUI

/// Shown only once the server confirmed the record. Its details appear only with a receipt.
struct RecordedLeaveReceipt: View {
    let receipt: RecordedLeave?
    let name: String
    let copy: LeaveCopy
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                Image(systemName: "checkmark.circle")
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.success)
                    .accessibilityHidden(true)
                Text(copy.text("record.receipt.title"))
                    .font(Font.five.cardTitle)
                    .foregroundStyle(Color.five.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("record-leave-receipt")
                if let receipt {
                    details(receipt)
                }
                FiveButton(copy.text("receipt.done"), role: .secondary, action: done)
                    .accessibilityIdentifier("record-leave-done")
            }
            .padding(CGFloat.five.screenMargin)
        }
    }

    @ViewBuilder
    private func details(_ receipt: RecordedLeave) -> some View {
        Text("\(name) · \(copy.days(receipt.workdays))")
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
        FiveStatusBadge(kind: copy.badge(receipt.status), label: copy.status(receipt.status))
        if !receipt.payrollMonths.isEmpty {
            let months = ApprovalsCopy(language: copy.language)
            EmployeeNote(text: copy.text(
                "record.receipt.payroll", receipt.payrollMonths.map(months.month).joined(separator: " · ")
            ))
        }
    }
}
