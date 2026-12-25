import CoreAuth
import Foundation

/// Something the hiring team wrote about a candidate.
public struct CandidateNote: Equatable, Sendable, Identifiable {
    public enum Audience: String, CaseIterable, Sendable {
        case team
        /// Only the writer reads it.
        case onlyMe = "private"
    }

    public let id: UUID
    public let text: String
    public let audience: Audience
    public let isMine: Bool
    public let createdAt: Date
}

public struct CandidateNoteDraft: Equatable, Sendable {
    public static let limit = 5000

    public let candidateID: UUID
    public let text: String
    public let audience: CandidateNote.Audience

    public init(candidateID: UUID, text: String, audience: CandidateNote.Audience) {
        self.candidateID = candidateID
        self.text = text
        self.audience = audience
    }
}

/// One interviewer's marks for an application.
public struct Scorecard: Equatable, Sendable, Identifiable {
    public enum Recommendation: String, Sendable {
        case strongNo = "strong_no"
        case no
        case yes
        case strongYes = "strong_yes"
    }

    public struct Rating: Equatable, Sendable {
        public let competency: String
        public let score: Decimal
        public let note: String?
        public let label: String?
        public let arabicLabel: String?
    }

    public let id: UUID
    public let isMine: Bool
    public let overall: Decimal?
    public let recommendation: Recommendation?
    public let createdAt: Date
    public let ratings: [Rating]
}

public struct CandidateRoleAddition: Equatable, Sendable {
    public let candidateID: UUID
    public let roleID: UUID

    public init(candidateID: UUID, roleID: UUID) {
        self.candidateID = candidateID
        self.roleID = roleID
    }
}

public extension LiveAPI {
    /// Newest first. The server leaves out notes this person may not read.
    func candidateNotes(_ scope: SessionScope, candidate: UUID) async -> Result<[CandidateNote], APIProblem> {
        await read(scope) { client in
            let data = try await client.getHiringCandidatesIdNotes(
                path: .init(id: candidate.uuidString.lowercased())
            ).ok.body.json.data
            return try data.notes.map { note in
                guard let audience = CandidateNote.Audience(rawValue: note.visibility.rawValue) else {
                    throw APIProblem(.unreachable)
                }
                return try CandidateNote(
                    id: AttendanceWire.id(note.id), text: note.body, audience: audience, isMine: note.mine,
                    createdAt: AttendanceWire.instant(note.createdAt)
                )
            }
        }
    }

    func addCandidateNote(
        _ scope: SessionScope, key: UUID, _ draft: CandidateNoteDraft
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            guard let visibility = Components.Schemas.PostHiringCandidatesIdNotesBody.visibilityPayload(
                rawValue: draft.audience.rawValue
            ) else { throw APIProblem(.invalid) }
            let data = try await client.postHiringCandidatesIdNotes(
                path: .init(id: draft.candidateID.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(body: draft.text, visibility: visibility))
            ).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    /// Returns the application the server made.
    func addCandidateToRole(
        _ scope: SessionScope, key: UUID, _ addition: CandidateRoleAddition
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postHiringRolesIdApplications(
                path: .init(id: addition.roleID.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(candidateId: addition.candidateID.uuidString.lowercased()))
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func applicationScorecards(_ scope: SessionScope, application: UUID) async -> Result<[Scorecard], APIProblem> {
        await read(scope) { client in
            let data = try await client.getHiringApplicationsIdScorecards(
                path: .init(id: application.uuidString.lowercased())
            ).ok.body.json.data
            return try data.scorecards.map { card in
                try Scorecard(
                    id: AttendanceWire.id(card.id), isMine: card.mine,
                    overall: HiringWire.amount(card.overall),
                    recommendation: card.recommendation.flatMap(Scorecard.Recommendation.init(rawValue:)),
                    createdAt: AttendanceWire.instant(card.createdAt),
                    ratings: card.ratings.map { rating in
                        try Scorecard.Rating(
                            competency: rating.competency, score: HiringWire.amount(rating.score) ?? 0,
                            note: HiringWire.text(rating.note), label: HiringWire.text(rating.label),
                            arabicLabel: HiringWire.text(rating.labelAr)
                        )
                    }
                )
            }
        }
    }
}
