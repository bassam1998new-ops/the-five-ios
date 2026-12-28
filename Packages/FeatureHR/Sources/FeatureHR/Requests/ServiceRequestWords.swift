import CoreNetwork
import Foundation

/// How a transport or accommodation request reads, to its sender and to whoever decides it.
extension ServiceRequest {
    func title(_ copy: WorkCopy) -> String {
        switch detail {
        case let .transportation(trip, _, _): copy("trip.\(trip.rawValue)")
        case let .accommodation(stay, _, _): copy("stay.\(stay.rawValue)")
        case nil: copy("service.title")
        }
    }

    /// Where, when, how much, why and what is attached.
    func lines(_ copy: WorkCopy) -> [String] {
        let days = startDay == endDay ? copy.day(startDay) : "\(copy.day(startDay)) – \(copy.day(endDay))"
        let what: [String] = switch detail {
        case let .transportation(_, origin, destination):
            [copy("route").replacing("%1", with: origin).replacing("%2", with: destination)]
        case let .accommodation(_, city, guests): [city, copy.plural("guests", guests)]
        case nil: []
        }
        let money = amountEGP.map { PayslipsCopy(language: copy.language).money(Decimal($0), currency: "EGP") }
        let attached = proofName.map { copy("proof.name", $0) }
        return what + [days, money, reason, attached].compactMap(\.self)
    }
}
