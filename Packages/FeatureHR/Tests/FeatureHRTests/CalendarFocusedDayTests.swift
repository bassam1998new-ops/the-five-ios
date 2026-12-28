import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Read one day after the month reaches the calendar limit")
struct CalendarFocusedDayTests {
    private func busy() async throws -> (SignedIn, CalendarModel) {
        let server = PreviewServer(enabling: ["calendar", "calendar-busy-fixture"])
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(features: [.calendar], destinations: [.management(.calendar)])
        let model = CalendarModel(context: context)
        await model.load()
        return (signedIn, model)
    }

    private func firstAndLast(_ model: CalendarModel) throws -> (first: String, last: String) {
        let dates = CalendarMonthLayout(period: model.period).dates
        let first = try #require(dates.first)
        let last = try #require(dates.last)
        return (WorkplaceTime.day(of: first), WorkplaceTime.day(of: last))
    }

    @Test func aLaterDateCanFindAnEventOmittedFromTheCappedMonth() async throws {
        let (signedIn, model) = try await busy()
        let days = try firstAndLast(model)
        #expect(model.currentRange?.isTruncated == true)
        #expect(model.dayCounts[days.first] == 100 && model.dayCounts[days.last] == nil)
        let before = await signedIn.server.requests.count
        model.selectDay(days.last)
        #expect(model.dayQuestion != nil && model.currentDayRange == nil && model.visibleDays.isEmpty)
        #expect(!model.canManage)
        await model.loadSelectedDay()
        let row = try #require(model.visibleDays.first?.events.first)
        #expect(model.visibleDays.first?.day == days.last)
        #expect(model.currentDayRange?.events.count == 1 && model.currentDayRange?.isTruncated == false)
        #expect(model.currentRange?.events.contains { $0.id == row.id } == false)
        #expect(model.event(row.id) == row && model.canChange(row))
        #expect(await signedIn.server.requests.dropFirst(before).filter { $0.hasPrefix("GET /v1/calendar/events") }
            .count == 1)
        #expect(await signedIn.server.writeKeys.isEmpty)
        // The grid represents only the month's loaded rows; the exact day's results are separate.
        #expect(model.dayCounts[days.last] == nil)
    }

    @Test func aFocusedDayThatAlsoReachesTheLimitRemainsIncomplete() async throws {
        let (_, model) = try await busy()
        let days = try firstAndLast(model)
        model.selectDay(days.first)
        await model.loadSelectedDay()
        #expect(model.currentDayRange?.isTruncated == true)
        #expect(model.visibleDays.first?.events.count == 100)
        model.status = .cancelled
        #expect(model.currentRange == nil && model.currentDayRange == nil && model.visibleDays.isEmpty)
        await model.load()
        #expect(model.currentRange?.isTruncated == false && model.dayQuestion == nil)
        #expect(model.visibleDays.isEmpty)
    }

    @Test func changingDatesRetiresAndRefreshesTheSeparateRead() async throws {
        let (signedIn, model) = try await busy()
        let days = try firstAndLast(model)
        model.selectDay(days.last)
        await model.loadSelectedDay()
        let firstRead = try #require(model.visibleDays.first?.events.first)
        model.selectDay(days.first)
        #expect(model.currentDayRange == nil && model.event(firstRead.id) == nil)
        await model.loadSelectedDay()
        #expect(model.visibleDays.first?.day == days.first)
        model.selectDay(days.last)
        #expect(model.currentDayRange == nil)
        await model.loadSelectedDay()
        let before = await signedIn.server.requests.count
        await model.loadSelectedDay()
        #expect(await signedIn.server.requests.count == before, "The same loaded day is not fetched again")
        model.showAllDays()
        #expect(model.dayQuestion == nil && model.visibleDays.first?.day == days.first)
    }

    @Test func aFailedDayReadDoesNotPretendTheDateIsEmptyAndCanRetry() async throws {
        let (signedIn, model) = try await busy()
        let days = try firstAndLast(model)
        model.selectDay(days.last)
        await signedIn.server.failNext("/v1/calendar/events", .offline)
        await model.loadSelectedDay()
        #expect(model.dayRange.problem?.kind == .unreachable && model.currentDayRange == nil && !model.canManage)
        await model.loadSelectedDay(force: true)
        #expect(model.dayRange.problem == nil && model.currentDayRange?.events.count == 1)
        #expect(model.canManage)
    }

    @Test func deniedFocusedReadDropsMonthAndDayAuthority() async throws {
        let (signedIn, model) = try await busy()
        let days = try firstAndLast(model)
        model.selectDay(days.last)
        await model.loadSelectedDay()
        await signedIn.server.setReach("calendar", "none", for: .owner)
        await model.loadSelectedDay(force: true)
        #expect(model.range.problem?.kind == .denied)
        #expect(model.currentRange == nil && model.currentDayRange == nil && model.days.isEmpty)
        #expect(model.dayCounts.isEmpty && !model.canManage)
        #expect(await signedIn.server.writeKeys.isEmpty)
    }
}
