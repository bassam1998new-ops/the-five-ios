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
    public enum Recommendation: String, CaseIterable, Sendable {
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

/// What an interview is scored against, in the workspace's words.
public struct ScorecardTemplate: Equatable, Sendable, Identifiable {
    public struct Competency: Equatable, Sendable, Identifiable {
        public let key: String
        public let label: String
        public let arabicLabel: String?
        public var id: String {
            key
        }
    }

    public let id: UUID
    public let name: String
    public let competencies: [Competency]
}

public struct ScorecardDraft: Equatable, Sendable {
    public struct Mark: Equatable, Sendable {
        public let competency: String
        public let score: Int
        public let note: String?

        public init(competency: String, score: Int, note: String?) {
            self.competency = competency
            self.score = score
            self.note = note
        }
    }

    public static let noteLimit = 500

    public let applicationID: UUID
    public let templateID: UUID
    public let marks: [Mark]
    public let recommendation: Scorecard.Recommendation?

    public var isValid: Bool {
        !marks.isEmpty && Set(marks.map(\.competency)).count == marks.count
            && marks.allSatisfy {
                !$0.competency.isEmpty && (1 ... 5).contains($0.score)
                    && ($0.note?.utf16.count ?? 0) <= Self.noteLimit
            }
    }

    public init(applicationID: UUID, templateID: UUID, marks: [Mark], recommendation: Scorecard.Recommendation?) {
        self.applicationID = applicationID
        self.templateID = templateID
        self.marks = marks
        self.recommendation = recommendation
    }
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

    /// The templates in use, in the workspace's order.
    func scorecardTemplates(_ scope: SessionScope) async -> Result<[ScorecardTemplate], APIProblem> {
        await read(scope) { client in
            let data = try await client.getHiringScorecardtemplates().ok.body.json.data
            let templates = try data.templates.map { template in
                try ScorecardTemplate(
                    id: AttendanceWire.id(template.id), name: template.name,
                    competencies: template.competencies.map {
                        .init(key: $0.key, label: $0.label, arabicLabel: HiringWire.text($0.labelAr))
                    }
                )
            }
            guard Set(templates.map(\.id)).count == templates.count, templates.allSatisfy({ template in
                Set(template.competencies.map(\.key)).count == template.competencies.count
                    && template.competencies.allSatisfy { !$0.key.isEmpty }
            }) else { throw APIProblem(.unreachable) }
            return templates
        }
    }

    func addScorecard(_ scope: SessionScope, key: UUID, _ draft: ScorecardDraft) async -> Result<UUID, APIProblem> {
        guard draft.isValid else { return .failure(APIProblem(.invalid)) }
        let result = await write(scope, key: key) { client, header in
            let data = try await client.postHiringApplicationsIdScorecards(
                path: .init(id: draft.applicationID.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    templateId: draft.templateID.uuidString.lowercased(),
                    ratings: draft.marks.map {
                        .init(competency: $0.competency, score: Double($0.score), note: $0.note)
                    },
                    recommendation: draft.recommendation?.rawValue
                ))
            ).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
        guard await authorization.owns(scope), !Task.isCancelled else { return .failure(.init(.signedOut)) }
        return result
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
