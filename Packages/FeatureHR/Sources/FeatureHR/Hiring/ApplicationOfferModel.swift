import CoreNetwork
import Foundation
import Observation

/// A navigation destination must still be the same application on the same candidate and role.
/// The offer endpoint, not a role label, stage, salary permission or local grant, decides the read.
@MainActor
@Observable
final class ApplicationOfferModel {
    struct Record: Sendable, Equatable {
        let candidateName: String
        let roleTitle: String?
        let response: ApplicationOfferStatus
    }

    enum Phase: Equatable {
        case idle, loading, current(Record), failed(APIProblem)
    }

    let candidateID: UUID
    let roleID: UUID
    let applicationID: UUID
    private(set) var phase = Phase.idle
    @ObservationIgnored private let parent: CandidatesModel
    @ObservationIgnored private var generation = UUID()

    init(parent: CandidatesModel, candidateID: UUID, roleID: UUID, applicationID: UUID) {
        self.parent = parent
        self.candidateID = candidateID
        self.roleID = roleID
        self.applicationID = applicationID
    }

    func load() async {
        let ticket = UUID()
        generation = ticket
        phase = .loading
        guard await verifyCandidate(ticket) != nil, isCurrent(ticket) else { return }

        switch await parent.api.applicationOfferStatus(parent.scope, application: applicationID) {
        case let .success(response):
            guard isCurrent(ticket) else { return }
            guard response.applicationID == applicationID else {
                phase = .failed(APIProblem(.unreachable))
                return
            }
            // The offer response names only the application. Prove the candidate/role linkage
            // again rather than retaining a name from a record merged or changed during the read.
            let title = await currentRoleTitle(ticket)
            guard isCurrent(ticket), phase == .loading,
                  let candidate = await verifyCandidate(ticket), isCurrent(ticket) else { return }
            phase = .current(Record(candidateName: candidate, roleTitle: title, response: response))
        case let .failure(problem):
            guard isCurrent(ticket) else { return }
            phase = .failed(APIProblem(problem.kind))
            // Offer denial is not necessarily loss of candidate access. Session retirement still
            // goes to the shared parent; the offer page never keeps the old status on any failure.
            if problem.kind == .signedOut || problem.kind == .updateRequired {
                await parent.tell(problem)
            }
        }
    }

    /// Clears the record synchronously on navigation/backgrounding, even if a read has not finished.
    func retire() {
        generation = UUID()
        phase = .idle
    }

    private func isCurrent(_ ticket: UUID) -> Bool {
        generation == ticket && !Task.isCancelled
    }

    /// A role title is optional presentation, not admission to offers. Only refresh a role that
    /// was already visible in the parent's authorized role list; never retain pay or other fields.
    private func currentRoleTitle(_ ticket: UUID) async -> String? {
        guard parent.roles.problem == nil, !parent.roles.isLoading, parent.roleTitle(roleID) != nil else { return nil }
        let result = await parent.api.hiringRole(parent.scope, id: roleID)
        guard isCurrent(ticket) else { return nil }
        switch result {
        case let .success(detail) where detail.role.id == roleID:
            return detail.role.title
        case let .failure(problem) where problem.kind == .signedOut || problem.kind == .updateRequired:
            phase = .failed(APIProblem(problem.kind))
            await parent.tell(problem)
            return nil
        default:
            // No title is better than displaying an old or inaccessible role name.
            return nil
        }
    }

    private func verifyCandidate(_ ticket: UUID) async -> String? {
        let result = await parent.api.hiringCandidate(parent.scope, id: candidateID)
        guard isCurrent(ticket) else { return nil }
        switch result {
        case let .success(detail):
            let applications = detail.applications.filter { $0.id == applicationID }
            guard detail.candidate.id == candidateID, applications.count == 1,
                  applications.first?.roleID == roleID
            else {
                phase = .failed(APIProblem(.notFound))
                return nil
            }
            return detail.candidate.name
        case let .failure(problem):
            phase = .failed(APIProblem(problem.kind))
            if problem.concernsSession { await parent.tell(problem) }
            return nil
        }
    }
}
