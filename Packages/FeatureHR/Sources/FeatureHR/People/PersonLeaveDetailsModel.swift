import CoreNetwork
import Foundation
import Observation

/// The aggregate ledger may not contain this employee. That is not a measured zero balance.
enum PersonLeaveBalance: Sendable, Equatable {
    case visible(LeaveBalances)
    case notReturned
}

/// The record's read-only leave tab. Unlike the general team-leave page, it never selects a new person
/// or records/withdraws leave. The website's record leaves tab is likewise a view of one employee.
@MainActor
@Observable
final class PersonLeaveDetailsModel: PersonDossierRetiring {
    let context: HRFeatureContext
    let personID: UUID
    private(set) var balances = LiveLoad<PersonLeaveBalance>()
    private(set) var history = LiveLoad<LeaveHistory>()
    private let admission: PersonDossierAdmission?
    private let scoped: PersonDossierAccess
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?
    let year: Int
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private var nextOffset = 0

    init(
        context: HRFeatureContext, person: UUID, admission: PersonDossierAdmission? = nil,
        year: Int = LeaveDay.today().year
    ) {
        self.context = context
        personID = person
        self.year = year
        self.admission = admission
        scoped = context.api.personDossier(context.scope, employee: person) { area in
            admission?.employee == person && admission?.allows(area) == true
        }
        admission?.follow(self)
    }

    private var admitted: Bool {
        admission?.employee == personID && admission?.allows(.leave) == true
    }

    func retireDossier() {
        ticket = UUID()
        history = LiveLoad()
        balances = LiveLoad()
        nextOffset = 0
        isLoadingMore = false
        moreProblem = nil
    }

    /// A returned balance proves only that the ledger includes the person, never that history is exhaustive.
    var hasReturnedBalance: Bool {
        guard case .some(.visible) = balances.value else { return false }
        return balances.problem == nil
    }

    func load() async {
        let current = UUID()
        ticket = current
        nextOffset = 0
        moreProblem = nil
        isLoadingMore = false
        guard admission?.checkCurrent() == true, admitted else {
            await clear(with: APIProblem(.denied), ticket: current)
            return
        }
        let first = await history.load(fresh: true) {
            let answer = await scoped.leaveHistory(offset: 0)
            guard admission?.checkCurrent() == true, admitted, ticket == current,
                  !Task.isCancelled else { return .failure(APIProblem(.denied)) }
            return answer
        }
        guard admission?.checkCurrent() == true, admitted, ticket == current, !Task.isCancelled else { return }
        nextOffset = history.value?.items.count ?? 0
        if let first, Self.removesAuthority(first) {
            await clear(with: first, ticket: current)
            context.noteEmployeeProblem(first)
            return
        }
        // The current contract offers only a team ledger. Keep the exact matching row and discard
        // the rest immediately. An absent or duplicated employee does not become an empty balance.
        let balanceProblem = await balances.load(fresh: true) {
            let answer = await scoped.leaveBalances(year: year)
            guard admission?.checkCurrent() == true, admitted, ticket == current,
                  !Task.isCancelled else { return .failure(APIProblem(.denied)) }
            return answer.flatMap { ledger in
                let matches = ledger.people.filter { $0.id == personID }
                if matches.count > 1 { return .failure(APIProblem(.unreachable)) }
                return .success(matches.isEmpty ? .notReturned : .visible(ledger.balances(of: personID)))
            }
        }
        guard admission?.checkCurrent() == true, admitted, ticket == current, !Task.isCancelled else { return }
        if let balanceProblem {
            // History and balances have separate web authority. A missing/denied balance never hides
            // a positively returned history; a retired session or app version does remove both.
            if [.signedOut, .updateRequired].contains(balanceProblem.kind) {
                await clear(with: balanceProblem, ticket: current)
            }
            context.noteEmployeeProblem(balanceProblem)
        }
    }

    func loadMore() async {
        guard admission?.checkCurrent() == true, admitted, !isLoadingMore, !history.isLoading,
              let shown = history.value,
              shown.hasMore else { return }
        let current = ticket, offset = nextOffset
        isLoadingMore = true
        moreProblem = nil
        let answer = await scoped.leaveHistory(offset: offset)
        guard admission?.checkCurrent() == true, admitted, ticket == current else { return }
        isLoadingMore = false
        guard !Task.isCancelled else { return }
        switch answer {
        case let .success(page):
            // Advance by the returned rows, not by deduplicated visible rows that may move between pages.
            nextOffset = offset + page.items.count
            history.replace(shown.adding(page))
        case let .failure(problem):
            if Self.removesAuthority(problem) {
                await clear(with: problem, ticket: current)
                context.noteEmployeeProblem(problem)
            } else {
                moreProblem = problem
            }
        }
    }

    private static func removesAuthority(_ problem: APIProblem) -> Bool {
        [.denied, .signedOut, .updateRequired, .notAvailable, .notFound].contains(problem.kind)
    }

    private func clear(with problem: APIProblem, ticket current: UUID) async {
        guard ticket == current else { return }
        await history.load(fresh: true) { .failure(problem) }
        guard ticket == current else { return }
        await balances.load(fresh: true) { .failure(problem) }
    }
}
