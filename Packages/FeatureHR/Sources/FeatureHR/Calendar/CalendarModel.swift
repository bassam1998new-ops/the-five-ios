import CoreNetwork
import Foundation
import Observation

struct CalendarDay: Identifiable {
    /// Nil gathers events that have no time yet.
    let day: String?
    let events: [CalendarEvent]

    var id: String {
        day ?? "untimed"
    }
}

/// What the page is asking for. A change means reading again.
struct CalendarQuestion: Equatable {
    let interval: DateInterval
    let status: CalendarEventStatus?
}

@MainActor
@Observable
final class CalendarModel {
    let context: HRFeatureContext
    private(set) var range = LiveLoad<CalendarRange>()
    /// A capped month cannot establish the contents of a particular day.
    private(set) var dayRange = LiveLoad<CalendarRange>()
    let write = OnceWrite()
    var period: CalendarPeriod {
        didSet {
            if period.interval != oldValue.interval || period.span != oldValue.span {
                selectedDay = nil
                retireDayRange()
            }
        }
    }

    /// Nil shows every date and unscheduled event in the current period.
    private(set) var selectedDay: String?
    /// Nil shows every status.
    var status: CalendarEventStatus? {
        didSet {
            if status != oldValue { retireDayRange() }
        }
    }

    private let now: () -> Date
    private var loaded: CalendarQuestion?
    private var loadedDay: CalendarQuestion?

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        period = CalendarPeriod(span: .month, anchor: now())
        _ = context.onRetirement { [weak self] in
            self?.range.retire(APIProblem(.denied))
            self?.loaded = nil
            self?.retireDayRange()
        }
    }

    var question: CalendarQuestion {
        CalendarQuestion(interval: period.interval, status: status)
    }

    /// Do not display records (or write authority) from the previous question while a new read starts.
    var isCurrentQuestion: Bool {
        loaded == question
    }

    var currentRange: CalendarRange? {
        isCurrentQuestion ? range.value : nil
    }

    /// The normal calendar read already accepts an arbitrary time range, so use one civil
    /// day to recover from a capped month. A complete month needs no additional request.
    var dayQuestion: CalendarQuestion? {
        guard currentRange?.isTruncated == true, !range.isLoading,
              let selectedDay, let date = WorkplaceTime.noon(of: selectedDay),
              let interval = period.calendar.dateInterval(of: .day, for: date)
        else { return nil }
        return CalendarQuestion(interval: interval, status: status)
    }

    var isCurrentDayQuestion: Bool {
        dayQuestion != nil && loadedDay == dayQuestion
    }

    var currentDayRange: CalendarRange? {
        isCurrentDayQuestion ? dayRange.value : nil
    }

    /// Neither a pending nor a failed refresh may expose a stale write grant.
    var canManage: Bool {
        guard !range.isLoading, range.problem == nil, currentRange?.canManage == true else { return false }
        if dayQuestion != nil {
            return currentDayRange?.canManage == true && dayRange.problem == nil && !dayRange.isLoading
        }
        return true
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    var days: [CalendarDay] {
        grouped(currentRange?.events ?? [], interval: period.interval)
    }

    private func grouped(
        _ rows: [CalendarEvent], interval: DateInterval, includesUntimed: Bool = true
    ) -> [CalendarDay] {
        let events = rows.filter { event in
            event.start.map { $0 >= interval.start && $0 < interval.end } ?? includesUntimed
        }.sorted {
            ($0.start ?? .distantFuture, $0.title, $0.id.uuidString) <
                ($1.start ?? .distantFuture, $1.title, $1.id.uuidString)
        }
        let grouped = Dictionary(grouping: events) { $0.start.map(WorkplaceTime.day(of:)) }
        return grouped.keys.sorted { ($0 ?? "9999") < ($1 ?? "9999") }
            .map { CalendarDay(day: $0, events: grouped[$0] ?? []) }
    }

    var visibleDays: [CalendarDay] {
        guard let selectedDay else { return days }
        if let dayQuestion {
            guard let currentDayRange else { return [] }
            return grouped(currentDayRange.events, interval: dayQuestion.interval, includesUntimed: false)
        }
        return days.filter { $0.day == selectedDay }
    }

    var dayCounts: [String: Int] {
        Dictionary(uniqueKeysWithValues: days.compactMap { day in
            day.day.map { ($0, day.events.count) }
        })
    }

    func event(_ id: UUID) -> CalendarEvent? {
        let available = dayQuestion == nil ? days : visibleDays
        return available.flatMap(\.events).first { $0.id == id }
    }

    func canChange(_ event: CalendarEvent) -> Bool {
        context.isCurrent() && !write.isLocked && canManage && self.event(event.id) == event && event
            .applicationID == nil
    }

    func selectDay(_ day: String) {
        guard period.span == .month, let date = WorkplaceTime.noon(of: day), period.contains(date) else { return }
        // Switching to Week should keep the chosen date in view without making another month read.
        period.anchor = date
        if selectedDay != day { retireDayRange() }
        selectedDay = day
    }

    func showAllDays() {
        selectedDay = nil
        retireDayRange()
    }

    private func retireDayRange() {
        loadedDay = nil
        dayRange.retire()
        // A late answer owns only the old instance and cannot restore a different day.
        dayRange = LiveLoad<CalendarRange>()
    }

    func load() async {
        guard context.isCurrent() else { return }
        let asked = question
        let fresh = loaded.map { $0 != asked } ?? false
        loaded = asked
        retireDayRange()
        await context.noteWorkProblem(range.load(fresh: fresh) { [context] in
            await context.currentWorkAPI.calendarEvents(
                context.scope, from: asked.interval.start, to: asked.interval.end, status: asked.status
            )
        })
        guard context.isCurrent(), question == asked, !Task.isCancelled else { return }
        await loadSelectedDay()
    }

    func loadSelectedDay(force: Bool = false) async {
        guard context.isCurrent(), let asked = dayQuestion else { return }
        if isCurrentDayQuestion, dayRange.isLoading || (!force && (dayRange.value != nil || dayRange.problem != nil)) {
            return
        }
        let reading = dayRange
        loadedDay = asked
        let problem = await reading.load(fresh: true) { [context] in
            await context.currentWorkAPI.calendarEvents(
                context.scope, from: asked.interval.start, to: asked.interval.end, status: asked.status
            )
        }
        guard context.isCurrent(), reading === dayRange, dayQuestion == asked, !Task.isCancelled else { return }
        if let problem {
            // Both reads use the same calendar grant. A denied or retired day must also clear
            // the month so restricted titles/counts cannot remain visible.
            if problem.kind == .denied || problem.kind == .signedOut {
                await range.load(fresh: true) { .failure(problem) }
            }
            context.noteWorkProblem(problem)
        }
    }

    func move(by step: Int) {
        period = period.moved(by: step)
    }

    func showToday() {
        period.anchor = now()
        selectDay(today)
    }

    /// Keeps a saved event on screen when it was moved to another period.
    func show(_ date: Date) {
        if !period.contains(date) {
            period.anchor = date
        }
        if selectedDay != nil {
            selectDay(WorkplaceTime.day(of: date))
        }
    }

    /// An event saved with another status than the one shown would drop out of sight.
    func show(_ saved: CalendarEventStatus) {
        if let status, status != saved {
            self.status = nil
        }
    }

    func delete(_ event: CalendarEvent) async -> Bool {
        guard canChange(event) else { return false }
        let interval = dayQuestion?.interval ?? question.interval
        let submit: @MainActor (UUID) async -> Result<UUID, APIProblem> = { [context] key in
            await context.currentWorkAPI.deleteCalendarEvent(context.scope, key: key, id: event.id)
        }
        return await write.runReviewed(
            context, reload: load, retryReview: { [context] in
                await Self.reviewDelete(event, interval: interval, context: context)
            }, submit
        ) != nil
    }

    /// The delete route has no CAS. Read the original range (including all statuses) and
    /// require the exact still-manageable event and stamp; absence/capping is not a receipt.
    private static func reviewDelete(
        _ original: CalendarEvent, interval: DateInterval, context: HRFeatureContext
    ) async -> Result<Bool, APIProblem> {
        let answer = await context.currentWorkAPI.calendarEvents(
            context.scope, from: interval.start, to: interval.end
        )
        guard context.isCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
        return answer.map { range in
            let matching = range.events.filter { $0.id == original.id }
            return range.canManage && matching.count == 1 && matching.first == original
                && original.applicationID == nil && !original.stamp.isEmpty
        }
    }

    /// A new event starts at 10:00 on the selected date, today or the first day of the period.
    func form(_ event: CalendarEvent?) -> CalendarFormModel {
        write.clear()
        let day = selectedDay ?? WorkplaceTime.day(of: period.contains(now()) ? now() : period.interval.start)
        let start = WorkplaceTime.instant(day: day, clock: "10:00") ?? now()
        let finished: @MainActor (Date?, CalendarEventStatus?) async -> Void = { [weak self] saved, status in
            if let saved {
                self?.show(saved)
            }
            if let status {
                self?.show(status)
            }
            await self?.load()
        }
        return CalendarFormModel(
            context: context, event: event, start: start, write: write, finished: finished
        )
    }
}

@MainActor
@Observable
final class CalendarFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new event.
    let event: CalendarEvent?
    let write: OnceWrite
    var title = ""
    var kind = CalendarEventKind.video
    var status = CalendarEventStatus.booked
    var start: Date
    var end: Date
    var place = ""
    private(set) var errorKey: String?
    private let finished: @MainActor (Date?, CalendarEventStatus?) async -> Void

    init(
        context: HRFeatureContext, event: CalendarEvent?, start: Date, write: OnceWrite = OnceWrite(),
        finished: @escaping @MainActor (Date?, CalendarEventStatus?) async -> Void
    ) {
        self.context = context
        self.event = event
        self.write = write
        self.finished = finished
        self.start = event?.start ?? start
        end = event?.end ?? (event?.start ?? start).addingTimeInterval(3600)
        guard let event else { return }
        title = event.title
        kind = event.kind
        status = event.status
        place = event.place ?? ""
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var invalidKey: String? {
        if !(1 ... 200).contains(trimmedTitle.utf16.count) {
            return "error.title"
        }
        if end <= start {
            return "error.end"
        }
        return place.utf16.count > 500 ? "error.place" : nil
    }

    var fields: CalendarEventFields? {
        guard invalidKey == nil else { return nil }
        return CalendarEventFields(
            title: trimmedTitle, kind: kind, start: start, end: end,
            place: place.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func save() async -> Bool {
        guard context.isCurrent(), !write.savedEarlier else { return false }
        errorKey = invalidKey
        guard context.isCurrent(), event?.applicationID == nil, let fields else { return false }
        let next = status == event?.status ? nil : status
        let saved: UUID? = await write.runReviewed(
            context,
            reload: { [finished] in await finished(nil, nil) },
            { [context, event] key in
                if let event {
                    await context.currentWorkAPI.updateCalendarEvent(
                        context.scope, key: key, id: event.id, stamp: event.stamp, fields, status: next
                    )
                } else {
                    await context.currentWorkAPI.createCalendarEvent(context.scope, key: key, fields)
                }
            }
        )
        if saved != nil {
            await finished(fields.start, event == nil ? .booked : status)
        }
        return saved != nil
    }
}
