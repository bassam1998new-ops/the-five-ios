import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Employee leave form")
struct LeaveFormTests {
    /// A page with a filled draft of a few working days, two months ahead.
    private func ready(_ page: EmployeePage) async throws -> LeaveModel {
        let model = try LeaveModel(context: page.context)
        await model.load()
        let form = model.form
        form.chooseDefaultType(model.types.value ?? [])
        form.start = form.today.adding(days: 60)
        form.end = form.today.adding(days: 64)
        await form.loadQuote(debounce: .zero)
        await form.loadBalances()
        return model
    }

    @Test func aCountNeverOutlivesItsDates() async throws {
        let page = try await EmployeePage()
        let form = try await ready(page).form
        #expect(form.submission != nil)
        form.end = form.end.adding(days: 1)
        #expect(form.submission == nil, "the new dates have no count yet")
        await form.loadQuote(debounce: .zero)
        #expect(form.submission?.endDate == form.end.key)
        form.start = form.end.adding(days: 3)
        #expect(form.end == form.start, "the end follows a later start")
    }

    @Test func aChangedScheduleIsCountedAgainAndAskedAgain() async throws {
        let page = try await EmployeePage()
        let form = try await ready(page).form
        let before = try #require(form.submission)
        await page.server.changeWorkSchedule()
        await form.send()
        #expect(form.receipt == nil)
        #expect(form.scheduleChanged)
        #expect(form.submission?.revision != before.revision)
        await form.send()
        #expect(form.receipt?.status == .pending)
        let keys = await page.server.writeKeys
        #expect(Set(keys).count == 2, "a changed request is a new action")
    }

    @Test func aLostAnswerLocksTheDraftAndChecksWithTheSameKey() async throws {
        let page = try await EmployeePage()
        let model = try await ready(page)
        let count = model.allRequests.count
        await page.server.failNext("/v1/leave/requests", .answerLost)
        await model.form.send()
        #expect(model.form.isLocked)
        #expect(model.form.receipt == nil)
        await model.form.write.retry()
        #expect(model.form.isSent)
        #expect(model.form.receipt == nil, "a repeat brings no details, so none are shown")
        await model.refresh()
        #expect(model.allRequests.count == count + 1)
        let keys = await page.server.writeKeys
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1)
        model.form.reset()
        #expect(!model.form.isSent)
    }

    @Test func moreThanTheBalanceCannotBeSent() async throws {
        let page = try await EmployeePage()
        let form = try await ready(page).form
        form.end = form.start.adding(days: 45)
        await form.loadQuote(debounce: .zero)
        #expect(form.isOverBalance)
        #expect(form.submission == nil)
        form.end = form.start.adding(days: 120)
        #expect(form.dateProblem == .tooLong)
    }

    @Test func aDayDoesNotMoveWithTheTimeZone() throws {
        let day = try #require(LeaveDay("2026-03-01"))
        #expect(LeaveDay(day.date) == day)
        #expect(day.adding(days: -1).key == "2026-02-28")
        let lateEvening = try #require(ServerDate.instant("2026-03-01T23:30:00Z"))
        #expect(LeaveDay.today(now: lateEvening).key == "2026-03-02")
    }
}

@MainActor
@Suite("Employee withdrawal and home")
struct EmployeeHomeTests {
    @Test func onlyAConfirmedWithdrawalChangesTheRow() async throws {
        let page = try await EmployeePage()
        let model = try LeaveModel(context: page.context)
        await model.load()
        let open = try #require(model.allRequests.first { $0.status.isOpen })
        await page.server.failNext("/cancel", .refused(status: 409, code: "conflict"))
        await model.withdraw(open.id)
        #expect(model.changedElsewhere == open.id)
        #expect(model.request(open.id)?.status == .pending)
        await model.withdraw(open.id)
        #expect(model.request(open.id)?.status == .cancelled)
        #expect(model.changedElsewhere == nil)
    }

    @Test func aLostWithdrawalIsConfirmedByCheckingAndReloads() async throws {
        let page = try await EmployeePage()
        let model = try LeaveModel(context: page.context)
        await model.load()
        let open = try #require(model.allRequests.first { $0.status.isOpen })
        await page.server.failNext("/cancel", .answerLost)
        await model.withdraw(open.id)
        let write = model.cancelWrite(for: open.id)
        #expect(write.unconfirmedDraft == open.id)
        await write.retry()
        #expect(write.isSaved)
        await model.withdrawConfirmed(open.id)
        #expect(model.request(open.id)?.status == .cancelled)
        #expect(await Set(page.server.writeKeys).count == 1)
    }

    @Test func oneFailingCardLeavesTheOthers() async throws {
        let page = try await EmployeePage()
        await page.server.failNext("/v1/payslips", .offline)
        let model = try EmployeeHomeModel(context: page.context)
        await model.load()
        #expect(model.payslips.payslips.problem != nil)
        #expect(model.waitingLeave?.status == .pending)
        #expect(model.leave.balances.value != nil)
        await model.payslips.load()
        #expect(model.latestPayslip != nil)
        #expect(model.links.map(\.destination).contains(.employee(.leave)))
    }

    @Test func anUnlinkedPersonReadsNoPersonalRecords() async throws {
        let page = try await EmployeePage(.office)
        let model = try EmployeeHomeModel(context: page.context)
        await model.load()
        #expect(!model.isLinked)
        #expect(!model.showsLeave)
        #expect(!model.showsPayslips)
        let requests = await page.server.requests
        #expect(!requests.contains { $0.contains("/v1/leave") || $0.contains("/v1/payslips") })
    }
}

@Suite("Employee copy")
struct EmployeeCopyTests {
    @Test(arguments: ["Leave", "Payslips", "EmployeeHome", "Checkin"])
    func everyKeyHasBothLanguages(table: String) {
        let english = FiveFeatureLocalization.keys(language: .english, table: table)
        let arabic = FiveFeatureLocalization.keys(language: .arabic, table: table)
        #expect(!english.isEmpty)
        #expect(english == arabic)
    }

    @Test func countsAndAmountsReadWellInArabic() {
        let leave = LeaveCopy(language: .arabic)
        #expect(leave.days(1) == "1 يوم")
        #expect(leave.days(2) == "2 يومان")
        #expect(leave.days(5) == "5 أيام")
        #expect(leave.days(11) == "11 يومًا")
        #expect(LeaveCopy(language: .english).days(Decimal(2.5)) == "2.5 days")
        let money = PayslipsCopy(language: .arabic).money(Decimal(10350.5), currency: "EGP")
        #expect(money.contains("10,350.50 EGP"))
    }
}

struct LeaveDefaultDayTests {
    @Test(arguments: [
        ("2026-12-24", "2026-12-28"), ("2026-12-25", "2026-12-28"), ("2026-12-26", "2026-12-28"),
        ("2026-12-27", "2026-12-28"), ("2026-12-28", "2026-12-29"), ("2026-12-30", "2026-12-31"),
    ])
    func aNewRequestDoesNotOpenOnAUsualDayOff(today: String, expected: String) throws {
        #expect(try #require(LeaveDay(today)).nextLikelyWorkday.key == expected)
    }
}
