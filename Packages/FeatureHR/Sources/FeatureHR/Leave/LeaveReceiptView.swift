import CoreNetwork
import DesignSystem
import SwiftUI

/// Shown only once the server confirmed the request. Its details appear only with a receipt.
struct LeaveReceiptView: View {
    let receipt: LeaveReceipt?
    let copy: LeaveCopy
    let open: (UUID) -> Void
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                Image(systemName: "checkmark.circle")
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.success)
                    .accessibilityHidden(true)
                Text(copy.text("receipt.title"))
                    .font(Font.five.cardTitle)
                    .foregroundStyle(Color.five.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("leave-receipt")
                if let receipt {
                    Text(copy.days(receipt.workdays))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    FiveStatusBadge(kind: copy.badge(receipt.status), label: copy.status(receipt.status))
                    FiveButton(copy.text("receipt.view")) { open(receipt.id) }
                        .accessibilityIdentifier("leave-receipt-view")
                }
                FiveButton(copy.text("receipt.done"), role: .secondary, action: done)
                    .accessibilityIdentifier("leave-receipt-done")
            }
            .padding(CGFloat.five.screenMargin)
        }
    }
}
