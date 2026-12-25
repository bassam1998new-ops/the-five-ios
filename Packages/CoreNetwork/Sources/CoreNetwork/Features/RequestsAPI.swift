import CoreAuth
import Foundation

/// Where a request to change one's own details stands.
public enum DetailsStatus: String, Sendable {
    case pending, done, declined, cancelled
}

/// The details a person asks People HR to change, rather than changing them themselves.
public enum DetailsField: String, Sendable, CaseIterable {
    case legalName = "legal_name"
    case phone
    case nationalID = "national_id"
    case bankAccount = "bank_account"
    case jobTitle = "job_title"
    case other
}

public struct DetailsRequest: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let field: DetailsField
    public let value: String
    public let reason: String?
    public let status: DetailsStatus
    /// What People HR wrote when answering.
    public let note: String?
    public let sentAt: Date
    public let canCancel: Bool
}

public struct DetailsChangeDraft: Sendable, Equatable {
    public let field: DetailsField
    public let value: String
    public let reason: String

    public init(field: DetailsField, value: String, reason: String) {
        self.field = field
        self.value = value
        self.reason = reason
    }
}

public enum ServiceStatus: String, Sendable {
    case pending, approved, rejected, cancelled
}

public enum TripKind: String, Sendable, CaseIterable {
    case oneWay = "one_way"
    case roundTrip = "round_trip"
    case dailyShuttle = "daily_shuttle"
    case reimbursement
}

public enum StayKind: String, Sendable, CaseIterable {
    case hotel
    case companyHousing = "company_housing"
    case allowance
}

/// What was asked for. A trip is on one day, a stay runs from its first day to its last.
public enum ServiceDetail: Sendable, Equatable {
    case transportation(trip: TripKind, origin: String, destination: String)
    case accommodation(stay: StayKind, city: String, guests: Int)
}

public struct ServiceRequest: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// Nil when the server's record no longer says.
    public let detail: ServiceDetail?
    public let status: ServiceStatus
    public let startDay: String
    public let endDay: String
    public let amountEGP: Double?
    public let reason: String?
    public let note: String?
    public let proofName: String?
    public let canCancel: Bool
}

public struct ServiceDraft: Sendable, Equatable {
    public let detail: ServiceDetail
    /// `yyyy-MM-dd`, the same day twice for a trip.
    public let startDay: String
    public let endDay: String
    public let amountEGP: Double?
    public let note: String
    /// The receipt or proof the server requires.
    public let proof: DocumentFile

    public init(
        detail: ServiceDetail, startDay: String, endDay: String, amountEGP: Double?, note: String, proof: DocumentFile
    ) {
        self.detail = detail
        self.startDay = startDay
        self.endDay = endDay
        self.amountEGP = amountEGP
        self.note = note
        self.proof = proof
    }
}

public extension LiveAPI {
    func detailsRequests(_ scope: SessionScope) async -> Result<[DetailsRequest], APIProblem> {
        await read(scope) { client in
            let data = try await client.getRequestsDetails().ok.body.json.data
            return try data.requests.map { item in
                guard let field = DetailsField(rawValue: item.field.rawValue),
                      let status = DetailsStatus(rawValue: item.status.rawValue)
                else { throw APIProblem(.unreachable) }
                return try DetailsRequest(
                    id: AttendanceWire.id(item.id), field: field, value: item.value, reason: item.reason,
                    status: status, note: item.note, sentAt: AttendanceWire.instant(item.createdAt),
                    canCancel: item.canCancel
                )
            }
        }
    }

    func sendDetails(_ scope: SessionScope, key: UUID, _ draft: DetailsChangeDraft) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            guard let field = Components.Schemas.PostRequestsDetailsBody.fieldPayload(rawValue: draft.field.rawValue)
            else { throw APIProblem(.invalid) }
            let data = try await client.postRequestsDetails(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    field: field, value: draft.value, reason: draft.reason.isEmpty ? nil : draft.reason
                ))
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func cancelDetailsRequest(_ scope: SessionScope, id: UUID) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            let data = try await client.postRequestsDetailsIdCancel(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: key)
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func serviceRequests(_ scope: SessionScope) async -> Result<[ServiceRequest], APIProblem> {
        await read(scope) { client in
            let data = try await client.getRequestsServices().ok.body.json.data
            return try data.requests.map { item in
                guard let status = ServiceStatus(rawValue: item.status.rawValue) else {
                    throw APIProblem(.unreachable)
                }
                return try ServiceRequest(
                    id: AttendanceWire.id(item.id), detail: serviceDetail(item), status: status,
                    startDay: item.startDate, endDay: item.endDate,
                    amountEGP: item.transportation?.amountEgp ?? item.accommodation?.amountEgp,
                    reason: item.reason, note: item.note, proofName: item.proofName, canCancel: item.canCancel
                )
            }
        }
    }

    /// Puts a proof in storage for the request that will be sent with `requestKey`.
    func uploadRequestProof(
        _ scope: SessionScope, requestKey: UUID, _ file: DocumentFile
    ) async -> Result<String, APIProblem> {
        await upload(scope, file, purpose: .request_proof, requestKey: requestKey)
    }

    /// `key` must be the one the proof at `proofPath` was uploaded for.
    func sendServiceRequest(
        _ scope: SessionScope, key: UUID, _ draft: ServiceDraft, proofPath: String
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postRequestsServices(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(serviceBody(draft, proofPath: proofPath))
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func cancelServiceRequest(_ scope: SessionScope, id: UUID) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            let data = try await client.postRequestsServicesIdCancel(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: key)
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }
}

private typealias WireService = Components.Schemas.GetRequestsServicesResponse.dataPayload.requestsPayloadPayload

private func serviceDetail(_ item: WireService) -> ServiceDetail? {
    if let trip = item.transportation, let kind = TripKind(rawValue: trip.tripKind) {
        return .transportation(trip: kind, origin: trip.origin, destination: trip.destination)
    }
    if let stay = item.accommodation, let kind = StayKind(rawValue: stay.stayKind) {
        return .accommodation(stay: kind, city: stay.city, guests: Int(stay.guests))
    }
    return nil
}

private func serviceBody(
    _ draft: ServiceDraft, proofPath: String
) throws -> Components.Schemas.PostRequestsServicesBody {
    typealias Body = Components.Schemas.PostRequestsServicesBody
    let note = draft.note.isEmpty ? nil : draft.note
    let file = draft.proof
    switch draft.detail {
    case let .transportation(trip, origin, destination):
        guard let kind = Body.Case1Payload.tripKindPayload(rawValue: trip.rawValue) else {
            throw APIProblem(.invalid)
        }
        return .case1(.init(
            kind: .transportation, date: draft.startDay, tripKind: kind, origin: origin, destination: destination,
            amountEgp: draft.amountEGP, note: note,
            proof: .init(path: proofPath, name: file.name, sizeBytes: file.data.count, contentType: file.contentType)
        ))
    case let .accommodation(stay, city, guests):
        guard let kind = Body.Case2Payload.stayKindPayload(rawValue: stay.rawValue) else {
            throw APIProblem(.invalid)
        }
        return .case2(.init(
            kind: .accommodation, checkInDate: draft.startDay, checkOutDate: draft.endDay, stayKind: kind,
            city: city, guests: guests, amountEgp: draft.amountEGP, note: note,
            proof: .init(path: proofPath, name: file.name, sizeBytes: file.data.count, contentType: file.contentType)
        ))
    }
}
