import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// Only the permitted comparison fields are retained. No notes, CV addresses, contact details
/// or current salary are kept; even expected salary is held without positive pay authority.
struct ComparedRoleCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let stage: HiringStage
    let match: Decimal?
    let expectedSalary: Decimal?
    let notice: String?
    let experience: String?
    let skills: [String]

    init(detail: HiringCandidateDetail, application: HiringApplication, payVisible: Bool) {
        id = detail.candidate.id
        name = detail.candidate.name
        stage = application.stage
        match = application.matchScore
        expectedSalary = payVisible ? detail.candidate.expectedSalary : nil
        notice = detail.candidate.noticePeriod
        experience = detail.candidate.experience
        skills = detail.candidate.skills
    }
}

struct RoleComparisonSnapshot: Equatable, Sendable {
    enum Field: String, CaseIterable, Hashable, Sendable {
        case stage, match, expectedSalary, notice, experience, skills
    }

    let roleID: UUID
    let roleTitle: String
    let first: ComparedRoleCandidate
    let second: ComparedRoleCandidate
    /// The current typed detail has no separate read-pay flag. Require positive pay authority
    /// on both records rather than accepting raw amounts returned without it.
    let payVisible: Bool

    func fields(differencesOnly: Bool) -> [Field] {
        Field.allCases.filter { field in
            (field != .expectedSalary || payVisible) && (!differencesOnly || differs(field))
        }
    }

    func differs(_ field: Field) -> Bool {
        switch field {
        case .stage: first.stage != second.stage
        case .match: first.match != second.match
        case .expectedSalary: payVisible && first.expectedSalary != second.expectedSalary
        case .notice: normalized(first.notice) != normalized(second.notice)
        case .experience: normalized(first.experience) != normalized(second.experience)
        case .skills:
            Set(first.skills.compactMap { normalized($0) }) != Set(second.skills.compactMap { normalized($0) })
        }
    }

    private func normalized(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().nilIfEmpty
    }
}

/// Reads both current candidate records and the selected role as one all-or-nothing comparison.
/// An inaccessible, archived or ambiguous application never becomes a partial comparison.
@MainActor
@Observable
final class RoleCandidateComparisonModel {
    let snapshot = LiveLoad<RoleComparisonSnapshot>()
    let roleID: UUID
    let candidateIDs: [UUID]
    var blind = false
    var differencesOnly = false
    @ObservationIgnored private let context: HRFeatureContext

    init(context: HRFeatureContext, roleID: UUID, candidateIDs: [UUID]) {
        self.context = context
        self.roleID = roleID
        self.candidateIDs = candidateIDs
    }

    func load() async {
        if let problem = await snapshot.load(fresh: true, read), problem.concernsSession { context.report(problem) }
    }

    /// Never retains a candidate snapshot on navigation away or after a failed refresh.
    func retire() async {
        await snapshot.refuse(APIProblem(.notFound))
    }

    private func read() async -> Result<RoleComparisonSnapshot, APIProblem> {
        guard context.can(.management(.roles)), context.can(.management(.candidates)), candidateIDs.count == 2,
              Set(candidateIDs).count == 2 else { return .failure(APIProblem(.denied)) }
        let role: HiringRoleDetail
        switch await context.api.hiringRole(context.scope, id: roleID) {
        case let .success(found): role = found
        case let .failure(problem): return .failure(problem)
        }
        guard role.role.id == roleID, role.role.status != .archived, !Task.isCancelled else {
            return .failure(APIProblem(.notFound))
        }
        let results = await pair()
        switch results {
        case let .success(rows):
            guard !Task.isCancelled, rows.count == 2, let first = rows.first, let second = rows.last else {
                return .failure(APIProblem(.signedOut))
            }
            let pay = rows.allSatisfy(\.detail.rights.canEditPay)
            return .success(RoleComparisonSnapshot(
                roleID: roleID, roleTitle: role.role.title,
                first: ComparedRoleCandidate(detail: first.detail, application: first.application, payVisible: pay),
                second: ComparedRoleCandidate(detail: second.detail, application: second.application, payVisible: pay),
                payVisible: pay
            ))
        case let .failure(problem):
            return .failure(problem)
        }
    }

    private struct Selected: Sendable {
        let detail: HiringCandidateDetail
        let application: HiringApplication
    }

    private func pair() async -> Result<[Selected], APIProblem> {
        var found: [Selected] = []
        for id in candidateIDs {
            switch await context.api.hiringCandidate(context.scope, id: id) {
            case let .success(detail):
                let applications = detail.applications.filter { $0.roleID == roleID && !$0.isArchived }
                guard detail.candidate.id == id, !detail.candidate.isArchived,
                      applications.count == 1, let application = applications.first
                else { return .failure(APIProblem(.notFound)) }
                found.append(Selected(detail: detail, application: application))
            case let .failure(problem):
                return .failure(problem)
            }
            guard !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
        }
        return .success(found)
    }
}
