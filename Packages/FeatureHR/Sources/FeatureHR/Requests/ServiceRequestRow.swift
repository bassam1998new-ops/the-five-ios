import CoreNetwork
import DesignSystem
import SwiftUI

struct ServiceRequestRow: View {
    let item: ServiceRequest
    let copy: WorkCopy
    let isBusy: Bool
    let cancel: () async -> Void

    var body: some View {
        RequestRow(
            title: title, lines: lines, badge: badge, status: copy("status.\(item.status.rawValue)"),
            answer: item.note, canCancel: item.canCancel, isBusy: isBusy, copy: copy,
            identifier: "requests-service-row", cancel: cancel
        )
    }

    private var title: String {
        switch item.detail {
        case let .transportation(trip, _, _): copy("trip.\(trip.rawValue)")
        case let .accommodation(stay, _, _): copy("stay.\(stay.rawValue)")
        case nil: copy("service.title")
        }
    }

    private var lines: [String] {
        let days = item.startDay == item.endDay
            ? copy.day(item.startDay) : "\(copy.day(item.startDay)) – \(copy.day(item.endDay))"
        let what: [String] = switch item.detail {
        case let .transportation(_, origin, destination): [route(origin, destination)]
        case let .accommodation(_, city, guests): [city, copy.plural("guests", guests)]
        case nil: []
        }
        let money = item.amountEGP.map {
            PayslipsCopy(language: copy.language).money(Decimal($0), currency: "EGP")
        }
        return what + [days, money, item.reason, item.proofName.map { copy("proof.name", $0) }].compactMap(\.self)
    }

    private func route(_ origin: String, _ destination: String) -> String {
        copy("route").replacingOccurrences(of: "%1", with: origin).replacingOccurrences(of: "%2", with: destination)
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
