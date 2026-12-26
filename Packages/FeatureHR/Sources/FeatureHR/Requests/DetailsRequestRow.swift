import CoreNetwork
import DesignSystem
import SwiftUI

struct DetailsRequestRow: View {
    let item: DetailsRequest
    let copy: WorkCopy
    let isBusy: Bool
    let cancel: () async -> Void

    var body: some View {
        RequestRow(
            title: copy("field.\(item.field.rawValue)"),
            lines: [item.value, item.reason, copy("sent", copy.day(of: item.sentAt))].compactMap(\.self),
            badge: badge, status: copy("status.\(item.status.rawValue)"), answer: item.note,
            canCancel: item.canCancel, isBusy: isBusy, copy: copy, identifier: "requests-details-row", cancel: cancel,
            attachment: EmptyView.init
        )
    }

    private var badge: FiveStatusKind {
        switch item.status {
        case .pending: .pending
        case .done: .approved
        case .declined: .rejected
        case .cancelled: .draft
        }
    }
}
