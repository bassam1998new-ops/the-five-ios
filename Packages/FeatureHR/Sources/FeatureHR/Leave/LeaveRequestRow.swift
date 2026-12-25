import CoreNetwork
import DesignSystem
import SwiftUI

struct LeaveRequestRow: View {
    let request: LeaveRequest
    let copy: LeaveCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            LeaveRequestSummary(request: request, copy: copy)
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("leave-request-row")
    }
}

/// The dates, type and state of one request.
struct LeaveRequestSummary: View {
    let request: LeaveRequest
    let copy: LeaveCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text("\(copy.range(request.startDate, request.endDate)) · \(copy.typeName(request))")
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            Text(copy.rowDetail(request))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            FiveStatusBadge(kind: copy.badge(request.status), label: copy.status(request.status))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
