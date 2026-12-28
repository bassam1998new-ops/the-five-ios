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
    @ObservationIgnored private var ticket = UUID()

    init(context: HRFeatureContext) {
        self.context = context
        write = SafeWrite { [context] confirmed, key in
            await context.managementAPI.applySchedule(context.scope, key: key, confirmed)
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        ticket = UUID()
        change = nil
        preview = nil
        problem = nil
        isPreviewing = false
        replacesCustom = false
        replacesFuture = false
        write.retire()
    }

    /// An unanswered change must be settled before another one is looked at.
    var waitsForAnswer: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    var confirmation: ScheduleConfirmation? {
        guard context.isCurrent(), let change, !write.isSaved, !isPreviewing else { return nil }
        return preview?.confirmation(of: change, replacingCustom: replacesCustom, replacingFuture: replacesFuture)
    }

    func makePreview(_ change: ScheduleChange) async {
        guard context.isCurrent(), !waitsForAnswer else { return }
        let current = UUID()
        ticket = current
        write.clear()
        self.change = change
        preview = nil
        problem = nil
        replacesCustom = false
        replacesFuture = false
        isPreviewing = true
        let result = await context.managementAPI.previewSchedule(context.scope, change)
        guard context.isCurrent(), ticket == current, self.change == change, !Task.isCancelled else { return }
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
        context.reportManagementProblem(problem)
    }
}

/// The shifts, and the people picked for one of them.
@MainActor
@Observable
final class ShiftsModel {
    static let limit = 500

    let context: HRFeatureContext
    private(set) var shifts = LiveLoad<[WorkShift]>()
    private(set) var people = LiveLoad<[ShiftPerson]>()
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
        context.onRetirement { [weak self] in
            self?.shifts = LiveLoad()
            self?.people = LiveLoad()
            self?.picked = []
            self?.shiftID = nil
        }
    }

    var selected: ScheduleChange? {
        guard context.isCurrent(), templates.waitingShift == nil, let shiftID,
              shifts.problem == nil, !shifts.isLoading,
              shifts.value?.contains(where: { $0.id == shiftID }) == true,
              people.problem == nil, !people.isLoading,
              Set(people.value?.map(\.id) ?? []).isSuperset(of: picked),
              (1 ... Self.limit).contains(picked.count) else { return nil }
        return .shift(shiftID, employees: picked.sorted { $0.uuidString < $1.uuidString })
    }

    func load() async {
        guard context.isCurrent() else { return }
        await note(shifts.load { [context] in await context.managementAPI.workShifts(context.scope) })
    }

    func open(_ shift: UUID) async {
        guard context.isCurrent(), shifts.value?.contains(where: { $0.id == shift }) == true else { return }
        let fresh = shiftID != shift
        if fresh {
            shiftID = shift
            picked = []
        }
        await note(people.load(fresh: fresh) { [context] in
            await context.managementAPI.shiftPeople(context.scope, shift: shift)
        })
    }

    func toggle(_ person: UUID) {
        guard context.isCurrent(), templates.waitingShift == nil,
              people.problem == nil, !people.isLoading,
              people.value?.contains(where: { $0.id == person }) == true else { return }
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
        context.reportManagementProblem(problem)
    }
}

/// The company's working week.
@MainActor
@Observable
final class WorkingDaysModel {
    let context: HRFeatureContext
    private(set) var days = LiveLoad<WorkingDays>()
    let change: ScheduleChangeModel
    /// What HR is choosing. Days not touched stay as the server has them.
    private(set) var edits: [WeekDay: WeekDayRule] = [:]

    init(context: HRFeatureContext) {
        self.context = context
        change = ScheduleChangeModel(context: context)
        context.onRetirement { [weak self] in
            self?.days = LiveLoad()
            self?.edits = [:]
        }
    }

    var week: [WeekDay: WeekDayRule] {
        (days.value?.week ?? [:]).merging(edits) { _, edit in edit }
    }

    var edited: ScheduleChange? {
        guard context.isCurrent(), days.problem == nil, !days.isLoading,
              let current = days.value?.week, week != current else { return nil }
        return .week(week)
    }

    func set(_ day: WeekDay, to rule: WeekDayRule) {
        guard context.isCurrent(), days.value != nil, !days.isLoading, days.problem == nil else { return }
        edits[day] = rule
    }

    func load() async {
        guard context.isCurrent() else { return }
        let problem = await days.load { [context] in await context.managementAPI.workingDays(context.scope) }
        context.reportManagementProblem(problem)
    }

    func saved() async {
        edits = [:]
        await load()
    }
}
