import CoreNetwork
import DesignSystem
import SwiftUI

struct ServiceRequestRow: View {
    let item: ServiceRequest
    let copy: WorkCopy
    let isBusy: Bool
    let preview: RemoteFilePreview
    let access: LiveAPI
    let stillCurrent: @MainActor () -> Bool
    let cancel: () async -> Void

    var body: some View {
        RequestRow(
            title: item.title(copy), lines: item.lines(copy), badge: badge,
            status: copy("status.\(item.status.rawValue)"),
            answer: item.note, canCancel: item.canCancel, isBusy: isBusy, copy: copy,
            identifier: "requests-service-row", cancel: cancel
        ) {
            RequestProofButton(request: item, preview: preview, copy: copy, access: access, stillCurrent: stillCurrent)
        }
    }

    private var badge: FiveStatusKind {
        switch item.status {
        case .pending: .pending
        case .approved: .approved
        case .rejected: .rejected
        case .cancelled: .draft
        }
    }
}
