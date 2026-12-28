import CoreNetwork
import Foundation
import Observation

/// Everyone's attendance: one day, or the list of people to read a month from.
@MainActor
@Observable
final class TeamAttendanceModel {
    enum Tab: String, CaseIterable {
        case day, people
    }

    static let filters: [TeamDayState] = [.present, .late, .absent, .onLeave, .expected]

    let context: HRFeatureContext
    private(set) var sheet = LiveLoad<TeamDaySheet>()
    private(set) var roster = LiveLoad<[TeamPerson]>()
    /// Kept here, so a change still waiting for its answer survives leaving its page.
    let shifts: ShiftsModel
    let week: WorkingDaysModel
    private(set) var day: String
    var tab = Tab.day
    var search = ""
    /// Nil shows everyone.
    var filter: TeamDayState?

    private let now: () -> Date

    init(context: HRFeatureContext, templates: ShiftTemplateStore? = nil, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        shifts = ShiftsModel(context: context, templates: templates)
        week = WorkingDaysModel(context: context)
        day = WorkplaceTime.day(of: now())
        context.onRetirement { [weak self] in
            self?.sheet = LiveLoad()
            self?.roster = LiveLoad()
        }
    }

    var canGoForward: Bool {
        day < WorkplaceTime.day(of: now())
    }

    var thisMonth: String {
        String(WorkplaceTime.day(of: now()).prefix(7))
    }

    var rows: [TeamDayRow] {
        guard context.isCurrent(), sheet.value?.evaluatedForCairoDate == WorkplaceTime.day(of: now()) else { return [] }
        return (sheet.value?.people ?? []).filter { (filter == nil || $0.state == filter) && matches($0.name) }
    }

    var people: [TeamPerson] {
        context.isCurrent() ? (roster.value ?? []).filter { matches($0.name) } : []
    }

    func load(fresh: Bool = false) async {
        guard context.isCurrent() else { return }
        switch tab {
        case .day:
            let wanted = day
            let evaluated = WorkplaceTime.day(of: now())
            await note(sheet.load(fresh: fresh) {
                let answer = await context.managementAPI.teamDay(context.scope, day: wanted)
                guard context.isCurrent(), self.day == wanted, WorkplaceTime.day(of: now()) == evaluated
                else { return .failure(APIProblem(.denied)) }
                return answer
                    .flatMap { $0.evaluatedForCairoDate == evaluated ? .success($0) : .failure(.init(.unreachable)) }
            })
        case .people:
            await note(roster.load { [context] in await context.managementAPI.teamPeople(context.scope) })
        }
    }

    func move(_ delta: Int) async {
        guard delta < 0 || canGoForward, let next = WorkplaceTime.day(day, adding: delta) else { return }
        day = next
        await load(fresh: true)
    }

    private func matches(_ name: String) -> Bool {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || name.localizedStandardContains(text)
    }

    private func note(_ problem: APIProblem?) {
        context.reportManagementProblem(problem)
    }
}

/// One person's month.
@MainActor
@Observable
final class PersonMonthModel {
    let context: HRFeatureContext
    let person: TeamPerson
    private(set) var month = LiveLoad<PersonMonth>()
    let selectedDay: SelectedTeamDayModel
    private(set) var shownMonth: String
    private let latest: String

    init(
        context: HRFeatureContext, person: TeamPerson, month: String, initialDay: String? = nil,
        latestMonth: String? = nil
    ) {
        self.context = context
        self.person = person
        shownMonth = month
        latest = latestMonth ?? month
        selectedDay = SelectedTeamDayModel(context: context, employee: person.id, selected: initialDay)
        context.onRetirement { [weak self] in self?.month = LiveLoad() }
    }

    var canGoForward: Bool {
        shownMonth < latest
    }

    func load(fresh: Bool = false) async {
        guard context.isCurrent() else { return }
        let wanted = shownMonth
        let problem = await month.load(fresh: fresh) { [context, person] in
            await context.managementAPI.personMonth(context.scope, person: person.id, month: wanted)
        }
        context.reportManagementProblem(problem)
    }

    func move(_ delta: Int) async {
        guard delta < 0 || canGoForward, let next = WorkplaceTime.month(shownMonth, adding: delta) else { return }
        shownMonth = next
        selectedDay.select(nil)
        await load(fresh: true)
    }
}
