import CoreNetwork
import Foundation
import Observation

/// One exact selected employee/day. The selected row is read first, then the existing eligibility
/// fact, if that date is in the server's review window. No manual-entry write exists on this surface.
@MainActor
@Observable
final class SelectedTeamDayModel {
    let context: HRFeatureContext
    let employee: UUID
    private(set) var selected: String?
    private(set) var day = LiveLoad<SelectedTeamDay>()
    let eligibility: ManualAttendanceEligibilityModel
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private let now: @MainActor () -> Date

    init(
        context: HRFeatureContext,
        employee: UUID,
        selected: String?,
        now: @escaping @MainActor () -> Date = Date.init
    ) {
        self.context = context
        self.employee = employee
        self.selected = selected
        self.now = now
        eligibility = ManualAttendanceEligibilityModel(
            context: context, authorityRevision: context.authorityRevision,
            isCurrent: { lease in
                context.isCurrent() && lease.scope == context.scope && lease.space == context.space
                    && lease.authorityRevision == context.authorityRevision
            },
            now: now
        )
        context.onRetirement { [weak self] in self?.retire() }
    }

    var isCurrent: Bool {
        context.isCurrent() && context.space == .management && context.can(.management(.attendance))
            && context.has(.attendanceTeam)
    }

    var today: String { WorkplaceTime.day(of: now()) }

    func select(_ date: String?) {
        ticket = UUID()
        selected = date
        day = LiveLoad()
        eligibility.clearSelection()
    }

    func load() async {
        guard isCurrent, let selected else { return }
        let current = UUID()
        ticket = current
        let evaluated = today
        eligibility.clearSelection()
        let problem = await day.load(fresh: true) {
            let answer = await context.managementAPI.selectedTeamDay(context.scope, person: employee, date: selected)
            guard self.isCurrent, self.ticket == current, self.today == evaluated else {
                return .failure(APIProblem(.denied))
            }
            return answer.flatMap { fact in
                fact.evaluatedForCairoDate == evaluated && fact.day == selected && fact.person.id == self.employee
                    ? .success(fact) : .failure(APIProblem(.unreachable))
            }
        }
        guard isCurrent, ticket == current, evaluated == today else { return }
        context.reportManagementProblem(problem)
        guard problem == nil, day.value?.person.id == employee,
              ManualAttendanceEligibility.isReviewDate(selected, evaluatedOn: evaluated) else { return }
        await eligibility.load(employeeID: employee, date: selected)
    }

    func currentDay(on evaluated: String) -> SelectedTeamDay? {
        guard isCurrent, let value = day.value, day.problem == nil, value.day == selected,
              value.evaluatedForCairoDate == evaluated else { return nil }
        return value
    }

    func retire() {
        ticket = UUID()
        selected = nil
        day = LiveLoad()
        eligibility.retire()
    }
}
