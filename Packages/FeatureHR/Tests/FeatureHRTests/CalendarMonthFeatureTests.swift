import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Calendar month")
struct CalendarMonthFeatureTests {
    private func noon(_ day: String) throws -> Date {
        try #require(WorkplaceTime.noon(of: day))
    }

    private func owner() async throws -> (SignedIn, CalendarModel) {
        let features: Set<HRServerFeature> = [.calendar]
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await signedIn.context(features: features, destinations: [.management(.calendar)])
        return (signedIn, CalendarModel(context: context))
    }

    @Test func leapMonthHasSundayFirstPaddingAndDecemberToJanuaryNavigation() throws {
        let leap = try CalendarPeriod(span: .month, anchor: noon("2024-02-29"))
        let layout = CalendarMonthLayout(period: leap)
        #expect(layout.slots.count == 35)
        #expect(layout.slots.prefix(4).allSatisfy { $0 == nil })
        #expect(layout.dates.count == 29)
        #expect(layout.dates.map(WorkplaceTime.day(of:)).last == "2024-02-29")
        #expect(layout.slots.suffix(2).allSatisfy { $0 == nil })

        let december = try CalendarPeriod(span: .month, anchor: noon("2026-12-31"))
        let january = december.moved(by: 1)
        #expect(WorkplaceTime.day(of: january.interval.start) == "2027-01-01")
        #expect(WorkplaceTime.day(of: january.moved(by: -1).interval.start) == "2026-12-01")
        #expect(december.contains(december.interval.end) == false)
        #expect(january.contains(december.interval.end))
    }

    @Test func aSixWeekMonthAndCairoClockChangeKeepEveryCivilDate() throws {
        let august = try CalendarPeriod(span: .month, anchor: noon("2026-08-15"))
        let layout = CalendarMonthLayout(period: august)
        #expect(layout.slots.count == 42 && layout.slots.prefix(6).allSatisfy { $0 == nil })

        let april = try CalendarPeriod(span: .month, anchor: noon("2026-04-24"))
        let dates = CalendarMonthLayout(period: april).dates
        let expected = (1 ... 30).map { String(format: "2026-04-%02d", $0) }
        #expect(dates.map(WorkplaceTime.day(of:)) == expected)
        #expect(dates.allSatisfy { WorkplaceTime.clock(of: $0) == "12:00" })
        #expect(dates.allSatisfy(april.contains))
    }

    @Test func weekdayAndFullDateLabelsFollowLanguageButKeepGregorianWesternDigits() throws {
        let date = try noon("2026-12-24")
        let period = CalendarPeriod(span: .month, anchor: date)
        #expect(period.weekdayLabels(.english).count == 7)
        #expect(period.weekdayLabels(.arabic).count == 7)
        #expect(period.weekdayLabels(.english) != period.weekdayLabels(.arabic))
        for language in FiveAppLanguage.allCases {
            let label = period.dayLabel(date, language)
            #expect(label.contains("24") && label.contains("2026"))
            #expect(!label.unicodeScalars.contains { (0x0660 ... 0x0669).contains($0.value) })
            let copy = WorkCopy(language: language, table: "Calendar")
            for count in [0, 1, 2, 3, 11, 100] {
                #expect(!copy.plural("month.count", count).hasPrefix("month.count"))
            }
        }
    }

    @Test func independentlySelectingADateUsesTheLoadedEventsAndKeepsDetails() async throws {
        let (signedIn, model) = try await owner()
        #expect(model.period.span == .month)
        #expect(model.currentRange == nil && !model.isCurrentQuestion)
        await model.load()
        let today = model.today
        let events = try #require(model.currentRange?.events)
        #expect(events.count == 2 && model.dayCounts[today] == 2 && model.canManage)
        let meeting = try #require(events.first { $0.applicationID == nil })
        let interview = try #require(events.first { $0.applicationID != nil })
        let reads = await signedIn.server.requests.count

        let free = try #require(CalendarMonthLayout(period: model.period).dates.first {
            WorkplaceTime.day(of: $0) != today
        })
        let freeDay = WorkplaceTime.day(of: free)
        model.selectDay(freeDay)
        #expect(model.visibleDays.isEmpty)
        #expect(model.dayCounts[today] == 2)
        #expect(await signedIn.server.requests.count == reads, "selecting a date is a local filter")
        #expect(WorkplaceTime.day(of: model.form(nil).start) == freeDay)

        model.selectDay(today)
        #expect(model.visibleDays.first?.events.map(\.id).contains(meeting.id) == true)
        #expect(model.event(meeting.id) == meeting && model.canChange(meeting))
        #expect(model.event(interview.id) == interview && !model.canChange(interview))
        model.showAllDays()
        #expect(model.selectedDay == nil && model.visibleDays.count == 1)
    }

    @Test func switchingFromMonthToWeekKeepsTheChosenDateAndDropsOldRows() async throws {
        let (_, model) = try await owner()
        await model.load()
        let first = WorkplaceTime.day(of: model.period.interval.start)
        model.selectDay(first)
        let selectedDate = try noon(first)
        model.period.span = .week
        #expect(model.period.contains(selectedDate) && model.selectedDay == nil)
        #expect(model.currentRange == nil && model.dayCounts.isEmpty && !model.canManage)
        await model.load()
        #expect(model.isCurrentQuestion)
        model.period.span = .month
        await model.load()
        model.showToday()
        #expect(model.selectedDay == model.today)
        model.move(by: 1)
        #expect(model.selectedDay == nil && model.currentRange == nil)
    }

    @Test func nextPeriodFailureDoesNotMasqueradeAsAnEmptyDayAndRetryRecovers() async throws {
        let (signedIn, model) = try await owner()
        await model.load()
        model.move(by: 3)
        #expect(model.currentRange == nil && model.dayCounts.isEmpty && !model.canManage)
        await signedIn.server.failNext("/v1/calendar/events", .offline)
        await model.load()
        #expect(model.range.problem?.kind == .unreachable && model.currentRange == nil)
        await model.load()
        #expect(model.range.problem == nil && model.currentRange?.events.isEmpty == true)
        #expect(model.dayCounts.isEmpty && model.canManage)
        model.showToday()
        #expect(model.currentRange == nil)
        await model.load()
        #expect(model.dayCounts[model.today] == 2)
    }

    @Test func failedRefreshDoesNotGiveWriteAuthorityAndRevocationDropsEveryEvent() async throws {
        let (signedIn, model) = try await owner()
        await model.load()
        let meeting = try #require(model.currentRange?.events.first { $0.applicationID == nil })
        await signedIn.server.failNext("/v1/calendar/events", .offline)
        await model.load()
        #expect(model.range.problem?.kind == .unreachable)
        #expect(model.event(meeting.id) == meeting && !model.canChange(meeting) && !model.canManage)
        await model.load()
        #expect(model.canChange(meeting))
        await signedIn.server.setReach("calendar", "none", for: .owner)
        await model.load()
        #expect(model.range.problem?.kind == .denied)
        #expect(model.currentRange == nil && model.days.isEmpty && model.dayCounts.isEmpty)
        #expect(model.event(meeting.id) == nil && !model.canManage)
        #expect(await !model.delete(meeting))
        #expect(await signedIn.server.writeKeys.isEmpty)
    }

    @Test func generatedRangeKeepsTheBoundaryEventOnlyInItsOwnMonth() async throws {
        let (signedIn, model) = try await owner()
        let boundary = model.period.interval.end
        let fields = CalendarEventFields(
            title: "Sample boundary event", kind: .phone, start: boundary, end: boundary.addingTimeInterval(3600),
            place: ""
        )
        let id = try await signedIn.api.createCalendarEvent(signedIn.scope, fields).get()
        await model.load()
        #expect(model.event(id) == nil)
        model.move(by: 1)
        await model.load()
        let day = WorkplaceTime.day(of: boundary)
        #expect(model.event(id)?.start == boundary)
        #expect(model.dayCounts[day, default: 0] >= 1)
        model.selectDay(day)
        #expect(model.visibleDays.first?.events.contains { $0.id == id } == true)
    }
}
