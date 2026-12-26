import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// The current, authorized offer for a single application. Absence is known only from an
/// explicit null result, never inferred from the pipeline stage or a refused response.
public struct ApplicationOfferStatus: Sendable, Equatable {
    public struct Offer: Sendable, Equatable {
        public let status: Status
        public let delivery: Delivery
        public let activated: Bool
    }

    public let applicationID: UUID
    public let offer: Offer?
}

public extension ApplicationOfferStatus.Offer {
    enum Status: String, Sendable, CaseIterable {
        case draft, sent, signed, recalled, voided
    }

    enum Delivery: String, Sendable, CaseIterable {
        case notSent = "not_sent"
        case pending, sent, failed, unconfirmed
    }
}

public extension LiveAPI {
    func applicationOfferStatus(
        _ scope: SessionScope, application: UUID
    ) async -> Result<ApplicationOfferStatus, APIProblem> {
        // Preserve the one session owner and generated operation. The narrow transport only enforces
        // the required-null distinction before the generated Swift Optional decodes the response.
        let checked = LiveAPI(
            serverURL: serverURL, network: network, authorization: authorization,
            transport: OfferReadTransport(base: transport)
        )
        return await checked.read(scope) { client in
            let data = try await client.getHiringApplicationsIdOfferstatus(
                path: .init(id: application.uuidString.lowercased())
            ).ok.body.json.data
            let id = try AttendanceWire.id(data.applicationId)
            guard id == application else { throw APIProblem(.unreachable) }
            guard let offer = data.offer else { return ApplicationOfferStatus(applicationID: id, offer: nil) }
            guard let status = ApplicationOfferStatus.Offer.Status(rawValue: offer.status.rawValue),
                  let delivery = ApplicationOfferStatus.Offer.Delivery(rawValue: offer.deliveryState.rawValue)
            else { throw APIProblem(.unreachable) }
            return ApplicationOfferStatus(
                applicationID: id, offer: .init(status: status, delivery: delivery, activated: offer.activated)
            )
        }
    }
}

/// The generated response's required nullable field can decode missing and explicit null alike.
/// Validate presence only; all actual field decoding, operation, headers and errors stay generated.
/// The response is small, ephemeral, and never logged or stored.
struct OfferReadTransport: ClientTransport {
    let base: any ClientTransport
    var requiredTimelineDates: Set<String> = []

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await base.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard response.status.code == 200 else { return (response, content) }
        guard let content else { throw APIProblem(.unreachable) }
        let bytes = try await Data(collecting: content, upTo: 64 * 1024)
        guard let envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let data = envelope["data"] as? [String: Any], data.keys.contains("offer")
        else { throw APIProblem(.unreachable) }
        if !requiredTimelineDates.isEmpty, !(data["offer"] is NSNull) {
            guard let offer = data["offer"] as? [String: Any], requiredTimelineDates.isSubset(of: offer.keys) else {
                throw APIProblem(.unreachable)
            }
        }
        return (response, HTTPBody(bytes))
    }
}
