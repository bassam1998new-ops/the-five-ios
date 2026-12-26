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
    let sheet = LiveLoad<TeamDaySheet>()
    let roster = LiveLoad<[TeamPerson]>()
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
    }

    var canGoForward: Bool {
        day < WorkplaceTime.day(of: now())
    }

    var thisMonth: String {
        String(WorkplaceTime.day(of: now()).prefix(7))
    }

    var rows: [TeamDayRow] {
        (sheet.value?.people ?? []).filter { (filter == nil || $0.state == filter) && matches($0.name) }
    }

    var people: [TeamPerson] {
        (roster.value ?? []).filter { matches($0.name) }
    }

    func load(fresh: Bool = false) async {
        switch tab {
        case .day:
            let wanted = day
            await note(sheet.load(fresh: fresh) { [context] in
                await context.api.teamDay(context.scope, day: wanted)
            })
        case .people:
            await note(roster.load { [context] in await context.api.teamPeople(context.scope) })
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
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}

/// One person's month.
@MainActor
@Observable
final class PersonMonthModel {
    let context: HRFeatureContext
    let person: TeamPerson
    let month = LiveLoad<PersonMonth>()
    private(set) var shownMonth: String
    private let latest: String

    init(context: HRFeatureContext, person: TeamPerson, month: String) {
        self.context = context
        self.person = person
        shownMonth = month
        latest = month
    }

    var canGoForward: Bool {
        shownMonth < latest
    }

    func load(fresh: Bool = false) async {
        let wanted = shownMonth
        let problem = await month.load(fresh: fresh) { [context, person] in
            await context.api.personMonth(context.scope, person: person.id, month: wanted)
        }
        if let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }

    func move(_ delta: Int) async {
        guard delta < 0 || canGoForward, let next = WorkplaceTime.month(shownMonth, adding: delta) else { return }
        shownMonth = next
        await load(fresh: true)
    }
}
