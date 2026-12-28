import CoreAuth
import CoreContracts
import Foundation

/// One line of the exchange on a leave request: HR's question or the employee's reply.
public struct LeaveMessage: Sendable, Equatable, Hashable {
    public enum Kind: String, Sendable {
        case question
        case reply
    }

    /// The longest question or reply.
    public static let limit = 1000

    public let kind: Kind
    public let text: String
    public let sentAt: Date

    init(kind: String, text: String, sentAt: String) throws {
        guard let kind = Kind(rawValue: kind) else { throw APIProblem(.unreachable) }
        self.kind = kind
        self.text = text
        self.sentAt = try AttendanceWire.instant(sentAt)
    }
}

/// What HR may ask an employee to send for a correction. `location` is not a file.
public enum ProofKind: String, Sendable, CaseIterable, Hashable {
    case photo
    case workplacePhoto = "workplace_photo"
    case video
    case location = "gps"

    public var contentTypes: [String] {
        switch self {
        case .photo, .workplacePhoto: ["image/jpeg", "image/png"]
        case .video: ["video/mp4", "video/webm"]
        case .location: []
        }
    }
}

/// HR's latest request for proof on a correction.
public struct EvidenceRequest: Sendable, Equatable, Hashable {
    public enum Status: String, Sendable {
        /// Waits for the employee.
        case open
        /// Waits for HR's decision.
        case answered
    }

    /// The longest and shortest note HR may write.
    public static let noteLength = 10 ... 500
    /// The largest file the server takes.
    public static let fileLimit = 20 * 1024 * 1024

    public let status: Status
    public let note: String
    public let proof: [ProofKind]
    public let received: [ProofKind]
    public let askedAt: Date
    public let answeredAt: Date?

    /// What the employee still has to send.
    public var missing: [ProofKind] {
        status == .open ? proof.filter { !received.contains($0) } : []
    }

    init(
        status: String, note: String, proof: [String], received: [String], askedAt: String, answeredAt: String?
    ) throws {
        guard let status = Status(rawValue: status) else { throw APIProblem(.unreachable) }
        self.status = status
        self.note = note
        self.proof = try proof.map(Self.kind)
        self.received = try received.map(Self.kind)
        self.askedAt = try AttendanceWire.instant(askedAt)
        self.answeredAt = try AttendanceWire.instant(ifPresent: answeredAt)
    }

    private static func kind(_ text: String) throws -> ProofKind {
        guard let kind = ProofKind(rawValue: text) else { throw APIProblem(.unreachable) }
        return kind
    }
}

public extension LiveAPI {
    /// HR or a manager asks the employee about a waiting leave request.
    func askAboutLeave(
        _ scope: SessionScope, key: UUID, id: UUID, message: String
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postLeaveRequestsIdQuestion(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(message: message))
            ).ok.body.json.data
            return try confirmed(data.id, is: id)
        }
    }

    /// The employee answers the question on their own request.
    func replyAboutLeave(
        _ scope: SessionScope, key: UUID, id: UUID, message: String
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postLeaveRequestsIdReply(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(message: message))
            ).ok.body.json.data
            return try confirmed(data.id, is: id)
        }
    }

    /// Attendance HR asks for proof. A new question replaces the open one.
    func askForProof(
        _ scope: SessionScope, key: UUID, id: UUID, note: String, proof: [ProofKind]
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let kinds = proof.compactMap {
                Components.Schemas.PostAttendanceCorrectionsIdQuestionBody.proofPayloadPayload(rawValue: $0.rawValue)
            }
            guard kinds.count == proof.count else { throw APIProblem(.invalid) }
            let data = try await client.postAttendanceCorrectionsIdQuestion(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(note: note, proof: kinds))
            ).ok.body.json.data
            return try confirmed(data.id, is: id)
        }
    }

    /// Gets an address for one file and puts the bytes there. The server keeps nothing until
    /// `finishEvidence`, so after a failure the whole step is simply done again.
    func uploadEvidence(
        _ scope: SessionScope, correction: UUID, proof: ProofKind, _ file: DocumentFile
    ) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, _ in
            guard let kind = Components.Schemas.PostAttendanceCorrectionsIdEvidenceBody
                .proofTypePayload(rawValue: proof.rawValue),
                let type = Components.Schemas.PostAttendanceCorrectionsIdEvidenceBody
                    .contentTypePayload(rawValue: file.contentType)
            else { throw APIProblem(.invalid) }
            let data = try await client.postAttendanceCorrectionsIdEvidence(
                path: .init(id: correction.uuidString.lowercased()),
                body: .json(.init(proofType: kind, contentType: type, byteSize: file.data.count))
            ).ok.body.json.data
            guard let url = URL(string: data.uploadUrl) else { throw APIProblem(.unreachable) }
            let evidence = try AttendanceWire.id(data.evidenceId)
            _ = try await storage(.put, url, body: file.data, contentType: file.contentType)
            return evidence
        }
    }

    /// Asks the server to check and keep an uploaded file. Safe to repeat.
    func finishEvidence(
        _ scope: SessionScope, correction: UUID, evidence: UUID
    ) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, _ in
            let data = try await client.postAttendanceCorrectionsIdEvidenceEvidenceIdFinish(
                path: .init(
                    id: correction.uuidString.lowercased(), evidenceId: evidence.uuidString.lowercased()
                )
            ).ok.body.json.data
            return try confirmed(data.id, is: correction)
        }
    }

    /// Sends the location HR asked for.
    func sendCorrectionLocation(
        _ scope: SessionScope, key: UUID, id: UUID, fix: DeviceFix
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postAttendanceCorrectionsIdLocation(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    lat: fix.latitude, lng: fix.longitude, accuracyM: fix.accuracyMeters,
                    fixAt: fix.takenAt.formatted(.iso8601)
                ))
            ).ok.body.json.data
            return try confirmed(data.id, is: id)
        }
    }

    /// A receipt for another record is not a confirmation of this change.
    private func confirmed(_ text: String, is id: UUID) throws -> UUID {
        guard try AttendanceWire.id(text) == id else { throw APIProblem(.unreachable) }
        return id
    }
}
