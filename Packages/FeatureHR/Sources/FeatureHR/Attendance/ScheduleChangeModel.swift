import CoreNetwork
import Foundation
import Observation

/// Preview, then confirm. One confirmed change keeps one key until the server answers for it.
@MainActor
@Observable
final class ScheduleChangeModel {
    let context: HRFeatureContext
    private(set) var change: ScheduleChange?
    private(set) var preview: SchedulePreview?
    /// Why the preview could not be made.
    private(set) var problem: APIProblem?
    private(set) var isPreviewing = false
    let write: SafeWrite<ScheduleConfirmation, Bool>
    var replacesCustom = false
    var replacesFuture = false

    init(context: HRFeatureContext) {
        self.context = context
        write = SafeWrite { [context] confirmed, key in
            await context.api.applySchedule(context.scope, key: key, confirmed)
        }
    }

    /// An unanswered change must be settled before another one is looked at.
    var waitsForAnswer: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    var confirmation: ScheduleConfirmation? {
        guard let change, !write.isSaved else { return nil }
        return preview?.confirmation(of: change, replacingCustom: replacesCustom, replacingFuture: replacesFuture)
    }

    func makePreview(_ change: ScheduleChange) async {
        guard !waitsForAnswer else { return }
        write.clear()
        self.change = change
        preview = nil
        problem = nil
        replacesCustom = false
        replacesFuture = false
        isPreviewing = true
        let result = await context.api.previewSchedule(context.scope, change)
        guard self.change == change else { return }
        isPreviewing = false
        switch result {
        case let .success(value):
            preview = value
        case let .failure(failure):
            problem = failure
            note(failure)
        }
    }

    func confirm() async {
        guard let confirmation else { return }
        await write.send(confirmation)
        note(write.problem)
    }

    private func note(_ problem: APIProblem?) {
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}

/// The shifts, and the people picked for one of them.
@MainActor
@Observable
final class ShiftsModel {
    static let limit = 500

    let context: HRFeatureContext
    let shifts = LiveLoad<[WorkShift]>()
    let people = LiveLoad<[ShiftPerson]>()
    let change: ScheduleChangeModel
    let templates: ShiftTemplateStore
    private(set) var shiftID: UUID?
    private(set) var picked: Set<UUID> = []

    init(context: HRFeatureContext, templates: ShiftTemplateStore? = nil) {
        self.context = context
        change = ScheduleChangeModel(context: context)
        self.templates = templates ?? ShiftTemplateStore(
            scope: context.scope,
            authorityRevision: 0,
            space: context.space
        )
    }

    var selected: ScheduleChange? {
        guard templates.waitingShift == nil, let shiftID, (1 ... Self.limit).contains(picked.count) else { return nil }
        return .shift(shiftID, employees: picked.sorted { $0.uuidString < $1.uuidString })
    }

    func load() async {
        await note(shifts.load { [context] in await context.api.workShifts(context.scope) })
    }

    func open(_ shift: UUID) async {
        let fresh = shiftID != shift
        if fresh {
            shiftID = shift
            picked = []
        }
        await note(people.load(fresh: fresh) { [context] in
            await context.api.shiftPeople(context.scope, shift: shift)
        })
    }

    func toggle(_ person: UUID) {
        guard templates.waitingShift == nil else { return }
        if picked.remove(person) == nil {
            picked.insert(person)
        }
    }

    /// The change was saved, so what is shown is read again.
    func saved() async {
        picked = []
        await load()
        if let shiftID {
            await open(shiftID)
        }
    }

    private func note(_ problem: APIProblem?) {
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}

/// The company's working week.
@MainActor
@Observable
final class WorkingDaysModel {
    let context: HRFeatureContext
    let days = LiveLoad<WorkingDays>()
    let change: ScheduleChangeModel
    /// What HR is choosing. Days not touched stay as the server has them.
    private(set) var edits: [WeekDay: WeekDayRule] = [:]

    init(context: HRFeatureContext) {
        self.context = context
        change = ScheduleChangeModel(context: context)
    }

    var week: [WeekDay: WeekDayRule] {
        (days.value?.week ?? [:]).merging(edits) { _, edit in edit }
    }

    var edited: ScheduleChange? {
        guard let current = days.value?.week, week != current else { return nil }
        return .week(week)
    }

    func set(_ day: WeekDay, to rule: WeekDayRule) {
        edits[day] = rule
    }

    func load() async {
        let problem = await days.load { [context] in await context.api.workingDays(context.scope) }
        if let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }

    func saved() async {
        edits = [:]
        await load()
    }
}
