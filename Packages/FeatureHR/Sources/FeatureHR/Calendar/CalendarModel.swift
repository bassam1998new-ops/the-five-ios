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
    var period: CalendarPeriod
    /// Nil shows every status.
    var status: CalendarEventStatus?
    private let now: () -> Date
    @ObservationIgnored private var loaded: CalendarQuestion?

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        period = CalendarPeriod(span: .week, anchor: now())
    }

    var question: CalendarQuestion {
        CalendarQuestion(interval: period.interval, status: status)
    }

    var days: [CalendarDay] {
        let events = (range.value?.events ?? []).sorted {
            ($0.start ?? .distantFuture, $0.title) < ($1.start ?? .distantFuture, $1.title)
        }
        let grouped = Dictionary(grouping: events) { $0.start.map(WorkplaceTime.day(of:)) }
        return grouped.keys.sorted { ($0 ?? "9999") < ($1 ?? "9999") }
            .map { CalendarDay(day: $0, events: grouped[$0] ?? []) }
    }

    func event(_ id: UUID) -> CalendarEvent? {
        range.value?.events.first { $0.id == id }
    }

    func canChange(_ event: CalendarEvent) -> Bool {
        range.value?.canManage == true && event.applicationID == nil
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

    func showToday() {
        period.anchor = now()
    }

    /// Keeps a saved event on screen when it was moved to another period.
    func show(_ date: Date) {
        if !period.contains(date) {
            period.anchor = date
        }
    }

    /// An event saved with another status than the one shown would drop out of sight.
    func show(_ saved: CalendarEventStatus) {
        if let status, status != saved {
            self.status = nil
        }
    }

    func delete(_ event: CalendarEvent) async -> Bool {
        await write.run(context, reload: load) { [context] in
            await context.api.deleteCalendarEvent(context.scope, id: event.id)
        } != nil
    }

    /// A new event starts at 10:00 today, or on the first day on screen when today is not shown.
    func form(_ event: CalendarEvent?) -> CalendarFormModel {
        write.clear()
        let day = WorkplaceTime.day(of: period.contains(now()) ? now() : period.interval.start)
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
