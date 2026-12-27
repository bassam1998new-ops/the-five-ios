import CoreAuth
import Foundation

/// A single application's non-financial offer chronology. Nil means the admitted reader
/// explicitly returned no offer or no recorded event, not a denied or incomplete response.
public struct ApplicationOfferTimeline: Sendable, Equatable {
    public struct Offer: Sendable, Equatable {
        public let status: ApplicationOfferStatus.Offer.Status
        public let delivery: ApplicationOfferStatus.Offer.Delivery
        public let activated: Bool
        public let sentAt: Date?
        public let candidateSignedAt: Date?
        public let expiresAt: Date?
    }

    public let applicationID: UUID
    public let offer: Offer?
}

public extension LiveAPI {
    func applicationOfferTimeline(
        _ scope: SessionScope, application: UUID
    ) async -> Result<ApplicationOfferTimeline, APIProblem> {
        // The wire has required nullable dates; the generated Optional alone cannot distinguish
        // a missing key from a recorded null. Only key presence is checked by this transport.
        let checked = LiveAPI(
            serverURL: serverURL, network: network, authorization: authorization,
            transport: OfferReadTransport(
                base: transport, requiredTimelineDates: ["sentAt", "candidateSignedAt", "expiresAt"]
            )
        )
        return await checked.read(scope) { client in
            let payload = try await client.getHiringApplicationsIdOffertimeline(
                path: .init(id: application.uuidString.lowercased())
            ).ok.body.json
            guard payload.ok else { throw APIProblem(.unreachable) }
            let data = payload.data
            let id = try AttendanceWire.id(data.applicationId)
            guard id == application else { throw APIProblem(.unreachable) }
            guard let offer = data.offer else { return ApplicationOfferTimeline(applicationID: id, offer: nil) }
            guard let status = ApplicationOfferStatus.Offer.Status(rawValue: offer.status.rawValue),
                  let delivery = ApplicationOfferStatus.Offer.Delivery(rawValue: offer.deliveryState.rawValue)
            else { throw APIProblem(.unreachable) }
            return ApplicationOfferTimeline(
                applicationID: id, offer: .init(
                    status: status, delivery: delivery, activated: offer.activated,
                    sentAt: offer.sentAt, candidateSignedAt: offer.candidateSignedAt, expiresAt: offer.expiresAt
                )
            )
        }
    }
}
