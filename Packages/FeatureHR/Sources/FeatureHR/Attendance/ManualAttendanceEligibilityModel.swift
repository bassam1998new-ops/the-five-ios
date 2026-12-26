import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation

/// Passive read model; no screen invokes it until manual attendance has a real supported journey.
/// A future current-space owner must provide the verified lease and retire it on a scope, revision,
/// space or lifecycle change. Neither a positive fact nor the absence of a refusal grants a write.
@MainActor
final class ManualAttendanceEligibilityModel {
    struct Lease: Equatable {
        let scope: SessionScope
        let authorityRevision: Int
        let space: HRSpace
    }

    struct Selection: Equatable {
        let employeeID: UUID
        let date: String
    }

    enum State: Equatable {
        case idle
        case loading(Selection)
        case reviewFact(ManualAttendanceEligibility)
        case unavailable(Selection, APIProblem.Kind)
        case retired
    }

    typealias Read = @MainActor (UUID, String) async -> Result<ManualAttendanceEligibility, APIProblem>

    private let context: HRFeatureContext
    private let lease: Lease
    private let isCurrent: @MainActor (Lease) -> Bool
    private let now: @MainActor () -> Date
    private let read: Read
    private var state: State = .idle
    private var ticket: UUID?

    init(
        context: HRFeatureContext, authorityRevision: Int, isCurrent: @escaping @MainActor (Lease) -> Bool,
        now: @escaping @MainActor () -> Date = Date.init, read: Read? = nil
    ) {
        self.context = context
        lease = Lease(scope: context.scope, authorityRevision: authorityRevision, space: context.space)
        self.isCurrent = isCurrent
        self.now = now
        self.read = read ?? { [context] employee, date in
            await context.api.manualAttendanceEligibility(context.scope, employee: employee, date: date)
        }
    }

    private var admitted: Bool {
        state != .retired && lease.authorityRevision >= 0 && lease.space == .management
            && context.can(.management(.attendance)) && context.has(.attendanceTeam) && isCurrent(lease)
    }

    private var today: String { WorkplaceTime.day(of: now()) }

    /// Never expose the last selected fact after authority changes or the Cairo evaluation day rolls.
    func snapshot() -> State {
        guard admitted else {
            retire()
            return .retired
        }
        if case let .reviewFact(fact) = state, fact.evaluatedForCairoDate != today {
            state = .unavailable(Selection(employeeID: fact.employeeID, date: fact.date), .unreachable)
        }
        return state
    }

    func load(employeeID: UUID, date: String) async {
        guard admitted else {
            retire()
            return
        }
        let selected = Selection(employeeID: employeeID, date: date)
        let evaluated = today
        ticket = nil
        guard ManualAttendanceEligibility.isReviewDate(date, evaluatedOn: evaluated) else {
            state = .unavailable(selected, .invalid)
            return
        }
        let current = UUID()
        ticket = current
        state = .loading(selected)
        let answer = await read(employeeID, date)
        guard admitted else {
            retire()
            return
        }
        guard ticket == current else { return }
        ticket = nil
        guard !Task.isCancelled else {
            state = .idle
            return
        }
        finish(answer, selection: selected, evaluated: evaluated)
    }

    private func finish(
        _ answer: Result<ManualAttendanceEligibility, APIProblem>,
        selection: Selection,
        evaluated: String
    ) {
        switch answer {
        case let .success(fact):
            let matching = fact.employeeID == selection.employeeID && fact.date == selection.date
            guard matching, fact.evaluatedForCairoDate == evaluated, today == evaluated else {
                state = .unavailable(selection, .unreachable)
                return
            }
            state = .reviewFact(fact)
        case let .failure(problem):
            if [.signedOut, .denied, .updateRequired].contains(problem.kind) {
                retire()
                context.report(problem)
            } else {
                state = .unavailable(selection, problem.kind)
            }
        }
    }

    func clearSelection() {
        guard admitted else {
            retire()
            return
        }
        ticket = nil
        state = .idle
    }

    func retire() {
        ticket = nil
        state = .retired
    }
}
