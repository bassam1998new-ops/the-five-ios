import CoreNetwork
import DesignSystem
import SwiftUI

struct LeaveRequestRow: View {
    let request: LeaveRequest
    let copy: LeaveCopy
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ownSummary
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("leave-request-row")
    }

    private var ownSummary: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                facts
                Spacer(minLength: CGFloat.five.space4)
                status
                Image(systemName: "chevron.forward")
                    .foregroundStyle(Color.five.chevron)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                facts
                status
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy.typeName(request))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            EmployeeNote(text: copy.range(request.startDate, request.endDate))
            EmployeeNote(text: copy.rowDetail(request))
        }
    }

    private var status: some View {
        FiveStatusBadge(kind: copy.badge(request.status), label: copy.status(request.status))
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
