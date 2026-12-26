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
    let range = LiveLoad<CalendarRange>()
    let write = OnceWrite()
    var period: CalendarPeriod {
        didSet {
            if period.interval != oldValue.interval || period.span != oldValue.span {
                selectedDay = nil
            }
        }
    }

    /// Nil shows every date and unscheduled event in the current period.
    private(set) var selectedDay: String?
    /// Nil shows every status.
    var status: CalendarEventStatus?
    private let now: () -> Date
    private var loaded: CalendarQuestion?

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        period = CalendarPeriod(span: .month, anchor: now())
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

    /// A failed refresh must not keep exposing a stale write grant.
    var canManage: Bool {
        currentRange?.canManage == true && range.problem == nil
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    var days: [CalendarDay] {
        let events = (currentRange?.events ?? []).filter {
            $0.start.map(period.contains) ?? true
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
        return days.filter { $0.day == selectedDay }
    }

    var dayCounts: [String: Int] {
        Dictionary(uniqueKeysWithValues: days.compactMap { day in
            day.day.map { ($0, day.events.count) }
        })
    }

    func event(_ id: UUID) -> CalendarEvent? {
        days.flatMap(\.events).first { $0.id == id }
    }

    func canChange(_ event: CalendarEvent) -> Bool {
        canManage && self.event(event.id) == event && event.applicationID == nil
    }

    func selectDay(_ day: String) {
        guard period.span == .month, let date = WorkplaceTime.noon(of: day), period.contains(date) else { return }
        // Switching to Week should keep the chosen date in view without making another month read.
        period.anchor = date
        selectedDay = day
    }

    func showAllDays() {
        selectedDay = nil
    }

    func load() async {
        let asked = question
        let fresh = loaded.map { $0 != asked } ?? false
        loaded = asked
        await context.noteEmployeeProblem(range.load(fresh: fresh) { [context] in
            await context.api.calendarEvents(
                context.scope, from: asked.interval.start, to: asked.interval.end, status: asked.status
            )
        })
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
        return await write.run(context, reload: load) { [context] in
            await context.api.deleteCalendarEvent(context.scope, id: event.id)
        } != nil
    }

    /// A new event starts at 10:00 on the selected date, today or the first day of the period.
    func form(_ event: CalendarEvent?) -> CalendarFormModel {
        write.clear()
        let day = selectedDay ?? WorkplaceTime.day(of: period.contains(now()) ? now() : period.interval.start)
        let start = WorkplaceTime.instant(day: day, clock: "10:00") ?? now()
        return CalendarFormModel(context: context, event: event, start: start) { [weak self] saved, status in
            if let saved {
                self?.show(saved)
            }
            if let status {
                self?.show(status)
            }
            await self?.load()
        }
    }
}

@MainActor
@Observable
final class CalendarFormModel: Identifiable {
    let context: HRFeatureContext
    /// Nil adds a new event.
    let event: CalendarEvent?
    let write = OnceWrite()
    var title = ""
    var kind = CalendarEventKind.video
    var status = CalendarEventStatus.booked
    var start: Date
    var end: Date
    var place = ""
    private(set) var errorKey: String?
    private let finished: @MainActor (Date?, CalendarEventStatus?) async -> Void

    init(
        context: HRFeatureContext, event: CalendarEvent?, start: Date,
        finished: @escaping @MainActor (Date?, CalendarEventStatus?) async -> Void
    ) {
        self.context = context
        self.event = event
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
        errorKey = invalidKey
        guard let fields else { return false }
        let next = status == event?.status ? nil : status
        let saved: UUID? = await write.run(context, reload: { await finished(nil, nil) }, { [context, event] in
            if let event {
                await context.api.updateCalendarEvent(
                    context.scope, id: event.id, stamp: event.stamp, fields, status: next
                )
            } else {
                await context.api.createCalendarEvent(context.scope, fields)
            }
        })
        if saved != nil {
            await finished(fields.start, event == nil ? .booked : status)
        }
        return saved != nil
    }
}
