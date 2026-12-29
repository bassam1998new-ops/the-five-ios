import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Independent current Employee workday")
struct OwnWorkdayFeatureTests {
    private struct Fixture {
        let me: SignedIn
        let context: HRFeatureContext
        let retirement: HRFeatureRetirement
        let reports: WorkdayReports
    }

    private func fixture(
        _ person: PreviewPerson = .employee, enabled: Bool = true
    ) async throws -> Fixture {
        let features: Set<HRServerFeature> = enabled ? [.home, .attendance, .checkin] : [.home, .attendance]
        let destinations: Set<HRSpaceDestination> = [
            .employee(.home), .employee(.attendance), .employee(.checkIn), .employee(.me),
        ]
        let me = try await SignedIn(person, server: PreviewServer(enabling: features))
        let base = try await me.context(features: features, destinations: destinations)
        let retirement = HRFeatureRetirement()
        let reports = WorkdayReports()
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: .employee, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: destinations, features: features, language: .english,
            open: base.open, report: { reports.problems.append($0) }, account: base.account, retirement: retirement
        )
        return Fixture(me: me, context: context, retirement: retirement, reports: reports)
    }

    @Test func scheduleAndRecordedAttendanceAreIndependentAndFailureNeverClearsTheOther() async throws {
        let setup = try await fixture()
        let home = EmployeeHomeModel(context: setup.context)
        await home.load()
        let recorded = try #require(home.todayAttendance)
        let plan = try #require(home.workday.schedule.value)
        #expect(plan.state == .working && plan.hours?.start == "09:00" && plan.day == recorded.day)
        await setup.me.server.failNext("/v1/attendance/me/workday", .refused(status: 403, code: "workspace_denied"))
        await home.workday.load()
        #expect(home.workday.schedule.value == nil && home.workday.schedule.problem?.kind == .denied)
        #expect(home.todayAttendance == recorded && setup.reports.problems.isEmpty)
        await home.workday.load()
        #expect(home.workday.schedule.value?.state == .working)
        await setup.me.server.failNext("/v1/attendance/me/day", .offline)
        await home.loadToday()
        #expect(home.todayAttendance == nil && home.workday.schedule.value?.state == .working)
        #expect(await setup.me.server.writeKeys.isEmpty)
        let calls = await setup.me.server.requests
        #expect(!calls.contains { $0.contains("/v1/checkin/") })
    }

    @Test func noScheduleCallsFromLimitedOrFlagOffPages() async throws {
        for (person, enabled) in [(PreviewPerson.office, true), (.employee, false)] {
            let setup = try await fixture(person, enabled: enabled)
            let model = OwnWorkdayModel(context: setup.context)
            let before = await setup.me.server.requests
            #expect(!model.isAdmitted)
            await model.load()
            let after = await setup.me.server.requests
            #expect(model.schedule.value == nil && after == before)
        }
    }

    @Test func aRetiredPageCannotPublishALateScheduleOrRequestAnother() async throws {
        let setup = try await fixture()
        let model = OwnWorkdayModel(context: setup.context)
        let hold = PreviewResponseHold()
        await setup.me.server.failNext("/v1/attendance/me/workday", .held(hold))
        let running = Task { await model.load() }
        defer { running.cancel() }
        let arrived = await hold.waitForArrival()
        #expect(arrived)
        setup.retirement.retire()
        await hold.release()
        await running.value
        #expect(model.schedule.value == nil && !model.isAdmitted)
        let before = await setup.me.server.requests
        await model.load()
        let after = await setup.me.server.requests
        #expect(after == before && setup.reports.problems.isEmpty)
    }

    @Test func loadedScheduleStopsBeingCurrentAtCairoMidnightWithoutANewRead() async throws {
        let setup = try await fixture()
        let clock = WorkdayTestClock()
        let model = OwnWorkdayModel(context: setup.context, now: { clock.now })
        let original = model.today
        await model.load()
        let loaded = try #require(model.currentWorkday(on: original))
        let before = await setup.me.server.requests

        let tomorrow = try #require(WorkplaceTime.day(original, adding: 1))
        clock.now = try #require(WorkplaceTime.noon(of: tomorrow))
        #expect(model.schedule.value == loaded)
        #expect(model.currentWorkday(on: original) == nil)
        #expect(model.currentWorkday(on: tomorrow) == nil)
        #expect(await setup.me.server.requests == before)
    }

    @Test func aScheduleCannotBeRelabelledAfterCairoMidnight() async throws {
        let setup = try await fixture()
        let clock = WorkdayTestClock()
        let model = OwnWorkdayModel(context: setup.context, now: { clock.now })
        let original = model.today
        let hold = PreviewResponseHold()
        await setup.me.server.failNext("/v1/attendance/me/workday", .held(hold))
        let running = Task { await model.load() }
        defer { running.cancel() }
        let arrived = await hold.waitForArrival()
        #expect(arrived)
        let tomorrow = try #require(WorkplaceTime.day(original, adding: 1))
        clock.now = try #require(WorkplaceTime.noon(of: tomorrow))
        await hold.release()
        await running.value
        #expect(model.today != original && model.schedule.value == nil)
    }
}

@MainActor
private final class WorkdayReports {
    var problems: [APIProblem] = []
}

@MainActor
private final class WorkdayTestClock {
    var now = Date()
}
