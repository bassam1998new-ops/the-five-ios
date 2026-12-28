import CoreAuth
import Foundation

/// The parts of a candidate that were changed. A part left out keeps what the server has.
public struct CandidateEdit: Equatable, Sendable {
    /// Amounts that were cleared.
    public enum Removable: String, Hashable, Sendable {
        case currentSalary
        case expectedSalary
    }

    public let candidateID: UUID
    public var name: String?
    /// An empty text clears the field.
    public var title: String?
    public var company: String?
    public var experience: String?
    public var city: String?
    public var email: String?
    public var phone: String?
    public var noticePeriod: String?
    public var skills: [String]?
    public var isWarm: Bool?
    public var currentSalary: Decimal?
    public var expectedSalary: Decimal?
    public var removed: Set<Removable> = []

    public init(candidateID: UUID) {
        self.candidateID = candidateID
    }
}

public struct CandidateArchiveChange: Equatable, Sendable {
    public let candidateID: UUID
    public let isArchived: Bool

    public init(candidateID: UUID, isArchived: Bool) {
        self.candidateID = candidateID
        self.isArchived = isArchived
    }
}

public extension LiveAPI {
    func updateCandidate(_ scope: SessionScope, key: UUID, _ edit: CandidateEdit) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await ExplicitNull.sending(Set(edit.removed.map(\.rawValue))) {
                try await client.patchHiringCandidatesId(
                    path: .init(id: edit.candidateID.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(.init(
                        name: edit.name, title: edit.title, company: edit.company, experience: edit.experience,
                        city: edit.city, email: edit.email, phone: edit.phone, noticePeriod: edit.noticePeriod,
                        skills: edit.skills, warm: edit.isWarm,
                        currentSalary: edit.currentSalary.map(HiringWire.number),
                        expectedSalary: edit.expectedSalary.map(HiringWire.number)
                    ))
                ).ok.body.json.data
            }
            return try AttendanceWire.id(data.id)
        }
    }

    /// Archives or restores. Repeating either changes nothing.
    func changeCandidateArchive(
        _ scope: SessionScope, key: UUID, _ change: CandidateArchiveChange
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let id = change.candidateID.uuidString.lowercased()
            let answer = if change.isArchived {
                try await client.postHiringCandidatesIdArchive(
                    path: .init(id: id), headers: .init(Idempotency_hyphen_Key: header)
                ).ok.body.json.data.id
            } else {
                try await client.postHiringCandidatesIdRestore(
                    path: .init(id: id), headers: .init(Idempotency_hyphen_Key: header)
                ).ok.body.json.data.id
            }
            return try AttendanceWire.id(answer)
        }
    }
}
