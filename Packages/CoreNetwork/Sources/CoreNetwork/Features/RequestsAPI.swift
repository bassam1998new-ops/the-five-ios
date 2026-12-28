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
    public let employeeName: String
    public let canCancel: Bool
    /// The server's answer for this person and this row.
    public let canDecide: Bool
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
    public let sentAt: Date
    public let employeeName: String
    public let canCancel: Bool
    public let canDecide: Bool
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
            try await client.getRequestsDetails().ok.body.json.data.requests.map { try DetailsRequest(wire: $0) }
        }
    }

    /// Everyone's requests, for People HR. Anyone else is refused.
    func waitingDetailsRequests(_ scope: SessionScope) async -> Result<[DetailsRequest], APIProblem> {
        await read(scope) { client in
            try await client.getRequestsDetailsWaiting().ok.body.json.data.requests.map { try DetailsRequest(wire: $0) }
        }
    }

    /// `approve` records it as done. The server changes no record: HR does that where the record is kept.
    func decideDetails(
        _ scope: SessionScope, key: UUID, id: UUID, verdict: ApprovalVerdict, note: String?
    ) async -> Result<DecisionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postRequestsDetailsIdDecision(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(decision: verdict == .approve ? .done : .declined, note: note))
            ).ok.body.json.data
            return try DecisionReceipt(id: data.id, verdict: verdict, expecting: id)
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

    func cancelDetailsRequest(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postRequestsDetailsIdCancel(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json.data
            guard try AttendanceWire.id(data.id) == id else { throw APIProblem(.unreachable) }
            return id
        }
    }

    func serviceRequests(_ scope: SessionScope) async -> Result<[ServiceRequest], APIProblem> {
        await read(scope) { client in
            try await client.getRequestsServices().ok.body.json.data.requests.map { try ServiceRequest(wire: $0) }
        }
    }

    /// Everyone's requests, for People HR. Anyone else is refused.
    func waitingServiceRequests(_ scope: SessionScope) async -> Result<[ServiceRequest], APIProblem> {
        await read(scope) { client in
            try await client.getRequestsServicesWaiting().ok.body.json.data.requests
                .map { try ServiceRequest(wire: $0) }
        }
    }

    func decideService(
        _ scope: SessionScope, key: UUID, id: UUID, verdict: ApprovalVerdict, note: String?
    ) async -> Result<DecisionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postRequestsServicesIdDecision(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(decision: verdict == .approve ? .approved : .rejected, note: note))
            ).ok.body.json.data
            return try DecisionReceipt(id: data.id, verdict: verdict, expecting: id)
        }
    }

    /// A short-lived link to the proof, for its sender and for People HR.
    func serviceProofLink(_ scope: SessionScope, id: UUID, filename: String) async -> Result<DocumentLink, APIProblem> {
        await read(scope) { client in
            let data = try await client.getRequestsServicesIdProof(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            guard let url = URL(string: data.url) else { throw APIProblem(.unreachable) }
            return DocumentLink(url: url, filename: filename)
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

    func cancelServiceRequest(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postRequestsServicesIdCancel(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json.data
            guard try AttendanceWire.id(data.id) == id else { throw APIProblem(.unreachable) }
            return id
        }
    }
}

/// The own list and the waiting list send the same rows under two generated types, so both are read as this.
private func row<Row: Decodable>(_ item: some Encodable) throws -> Row {
    try JSONDecoder().decode(Row.self, from: JSONEncoder().encode(item))
}

private struct DetailsRow: Decodable {
    let id: String
    let field: String
    let value: String
    let reason: String?
    let status: String
    let note: String?
    let createdAt: String
    let employeeName: String
    let canCancel: Bool
    let canDecide: Bool
}

private struct ServiceRow: Decodable {
    struct Trip: Decodable {
        let tripKind: String
        let origin: String
        let destination: String
        let amountEgp: Double?
    }

    struct Stay: Decodable {
        let stayKind: String
        let city: String
        let guests: Double
        let amountEgp: Double?
    }

    let id: String
    let status: String
    let startDate: String
    let endDate: String
    let reason: String?
    let note: String?
    let createdAt: String
    let employeeName: String
    let proofName: String?
    let transportation: Trip?
    let accommodation: Stay?
    let canCancel: Bool
    let canDecide: Bool

    var detail: ServiceDetail? {
        if let trip = transportation, let kind = TripKind(rawValue: trip.tripKind) {
            return .transportation(trip: kind, origin: trip.origin, destination: trip.destination)
        }
        if let stay = accommodation, let kind = StayKind(rawValue: stay.stayKind) {
            return .accommodation(stay: kind, city: stay.city, guests: Int(stay.guests))
        }
        return nil
    }
}

private extension DetailsRequest {
    init(wire: some Encodable) throws {
        let item: DetailsRow = try row(wire)
        guard let field = DetailsField(rawValue: item.field), let status = DetailsStatus(rawValue: item.status) else {
            throw APIProblem(.unreachable)
        }
        try self.init(
            id: AttendanceWire.id(item.id), field: field, value: item.value, reason: item.reason, status: status,
            note: item.note, sentAt: AttendanceWire.instant(item.createdAt), employeeName: item.employeeName,
            canCancel: item.canCancel, canDecide: item.canDecide
        )
    }
}

private extension ServiceRequest {
    init(wire: some Encodable) throws {
        let item: ServiceRow = try row(wire)
        guard let status = ServiceStatus(rawValue: item.status) else { throw APIProblem(.unreachable) }
        try self.init(
            id: AttendanceWire.id(item.id), detail: item.detail, status: status, startDay: item.startDate,
            endDay: item.endDate, amountEGP: item.transportation?.amountEgp ?? item.accommodation?.amountEgp,
            reason: item.reason, note: item.note, proofName: item.proofName,
            sentAt: AttendanceWire.instant(item.createdAt), employeeName: item.employeeName,
            canCancel: item.canCancel, canDecide: item.canDecide
        )
    }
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
