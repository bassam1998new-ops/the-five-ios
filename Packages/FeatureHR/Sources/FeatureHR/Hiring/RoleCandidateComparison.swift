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
    let panel: RoleComparisonPanel?

    init(
        detail: HiringCandidateDetail,
        application: HiringApplication,
        payVisible: Bool,
        panel: RoleComparisonPanel? = nil
    ) {
        id = detail.candidate.id
        name = detail.candidate.name
        stage = application.stage
        match = application.matchScore
        expectedSalary = payVisible ? detail.candidate.expectedSalary : nil
        notice = detail.candidate.noticePeriod
        experience = detail.candidate.experience
        skills = detail.candidate.skills
        self.panel = panel
    }
}

struct RoleComparisonSnapshot: Equatable, Sendable {
    enum Field: String, CaseIterable, Hashable, Sendable {
        case stage, match, expectedSalary, notice, experience, skills, panelCount, panelMean, panelVotes
    }

    let roleID: UUID
    let roleTitle: String
    let roleSkills: [String]
    let first: ComparedRoleCandidate
    let second: ComparedRoleCandidate
    /// The current typed detail has no separate read-pay flag. Require positive pay authority
    /// on both records rather than accepting raw amounts returned without it.
    let payVisible: Bool

    func fields(differencesOnly: Bool) -> [Field] {
        Field.allCases.filter { field in
            (field != .expectedSalary || payVisible) && (hasPanels || !field.isPanel)
                && (!differencesOnly || differs(field))
        }
    }

    var hasPanels: Bool { first.panel != nil && second.panel != nil }

    var competencyKeys: [String] {
        Set((first.panel?.rubric ?? []).map(\.id) + (second.panel?.rubric ?? []).map(\.id)).sorted()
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
        case .panelCount: first.panel?.count != second.panel?.count
        case .panelMean: first.panel?.mean != second.panel?.mean
        case .panelVotes: first.panel?.votes != second.panel?.votes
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
    private(set) var snapshot = LiveLoad<RoleComparisonSnapshot>()
    let roleID: UUID
    let candidateIDs: [UUID]
    var blind = false
    var differencesOnly = false
    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private let api: LiveAPI

    init(context: HRFeatureContext, roleID: UUID, candidateIDs: [UUID]) {
        self.context = context
        api = context.currentWorkAPI
        self.roleID = roleID
        self.candidateIDs = candidateIDs
        _ = context.onRetirement { [weak self] in self?.snapshot = LiveLoad() }
    }

    func load() async {
        guard context.isCurrent() else { snapshot = LiveLoad(); return }
        let reading = snapshot
        if let problem = await reading.load(fresh: true, read), reading === snapshot, problem.concernsSession {
            context.report(problem)
        }
    }

    /// Never retains a candidate snapshot on navigation away or after a failed refresh.
    func retire() async {
        snapshot = LiveLoad()
    }

    private func read() async -> Result<RoleComparisonSnapshot, APIProblem> {
        guard context.can(.management(.roles)), context.can(.management(.candidates)), candidateIDs.count == 2,
              Set(candidateIDs).count == 2 else { return .failure(APIProblem(.denied)) }
        let role: HiringRoleDetail
        switch await api.hiringRole(context.scope, id: roleID) {
        case let .success(found): role = found
        case let .failure(problem): return .failure(problem)
        }
        guard role.role.id == roleID, role.role.status != .archived, context.isCurrent(), !Task.isCancelled else {
            return .failure(APIProblem(.notFound))
        }
        let results = await pair()
        switch results {
        case let .success(rows):
            guard !Task.isCancelled, rows.count == 2, let first = rows.first, let second = rows.last else {
                return .failure(APIProblem(.signedOut))
            }
            return await currentComparison(role, first, second)
        case let .failure(problem):
            return .failure(problem)
        }
    }

    /// Panel reads are separately authorized and optional. A failed panel is never a zero count.
    private func currentComparison(
        _ originalRole: HiringRoleDetail, _ first: Selected, _ second: Selected
    ) async -> Result<RoleComparisonSnapshot, APIProblem> {
        let firstPanel = await api.applicationScorecards(context.scope, application: first.application.id)
        guard context.isCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
        let secondPanel = await api.applicationScorecards(context.scope, application: second.application.id)
        for result in [firstPanel, secondPanel] {
            if case let .failure(problem) = result, problem.concernsSession, problem.kind != .denied {
                return .failure(problem)
            }
        }
        let panelOne = try? firstPanel.get()
        let panelTwo = try? secondPanel.get()
        let panels = (panelOne.flatMap(RoleComparisonPanel.init), panelTwo.flatMap(RoleComparisonPanel.init))
        // A record moved or archived while panel data was in flight cannot receive that old panel.
        let current = await pair()
        guard case let .success(rows) = current, rows.count == 2,
              rows[0].application.id == first.application.id, rows[1].application.id == second.application.id
        else {
            if case let .failure(problem) = current { return .failure(problem) }
            return .failure(APIProblem(.notFound))
        }
        let roleAnswer = await api.hiringRole(context.scope, id: roleID)
        guard case let .success(role) = roleAnswer, role.role.id == originalRole.role.id,
              role.role.status != .archived, context.isCurrent(), !Task.isCancelled
        else {
            if case let .failure(problem) = roleAnswer { return .failure(problem) }
            return .failure(APIProblem(.notFound))
        }
        let pay = rows.allSatisfy(\.detail.rights.canEditPay)
        let both = panels.0 != nil && panels.1 != nil
        return .success(RoleComparisonSnapshot(
            roleID: roleID, roleTitle: role.role.title, roleSkills: role.role.skills,
            first: ComparedRoleCandidate(detail: rows[0].detail, application: rows[0].application,
                                         payVisible: pay, panel: both ? panels.0 : nil),
            second: ComparedRoleCandidate(detail: rows[1].detail, application: rows[1].application,
                                          payVisible: pay, panel: both ? panels.1 : nil),
            payVisible: pay
        ))
    }

    private struct Selected: Sendable {
        let detail: HiringCandidateDetail
        let application: HiringApplication
    }

    private func pair() async -> Result<[Selected], APIProblem> {
        var found: [Selected] = []
        for id in candidateIDs {
            switch await api.hiringCandidate(context.scope, id: id) {
            case let .success(detail):
                let applications = detail.applications.filter { $0.roleID == roleID && !$0.isArchived }
                guard detail.candidate.id == id, !detail.candidate.isArchived,
                      applications.count == 1, let application = applications.first
                else { return .failure(APIProblem(.notFound)) }
                found.append(Selected(detail: detail, application: application))
            case let .failure(problem):
                return .failure(problem)
            }
            guard context.isCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
        }
        return .success(found)
    }
}

extension RoleComparisonSnapshot.Field {
    var isPanel: Bool {
        [.panelCount, .panelMean, .panelVotes].contains(self)
    }
}
