import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("HR's side of leave")
struct TeamLeaveTests {
    private func recording(
        _ server: PreviewServer = PreviewServer()
    ) async throws -> (RecordLeaveModel, SignedIn) {
        let signedIn = try await SignedIn(.owner, server: server)
        let model = try await RecordLeaveModel(context: signedIn.context())
        await model.load()
        return (model, signedIn)
    }

    private func choose(_ model: RecordLeaveModel, daysFromNow: Int, length: Int = 0) async throws {
        model.draft.employeeID = try #require(model.people.value?.people.first).id
        model.draft.start = model.draft.today.adding(days: daysFromNow)
        model.draft.end = model.draft.start.adding(days: length)
        await model.draft.loadQuote(debounce: .zero)
        await model.draft.loadBalances()
    }

    @Test func leaveRecordedForAColleagueWaitsForApproval() async throws {
        let (model, signedIn) = try await recording()
        #expect(model.record == nil)
        try await choose(model, daysFromNow: 100, length: 6)
        await model.send()
        let receipt = try #require(model.receipt)
        #expect(receipt.status == .pending)
        #expect(receipt.workdays == 5)
        #expect(await signedIn.server.writeKeys.count == 1)
    }

    @Test func pastDatesAreAllowedForHR() async throws {
        let (model, _) = try await recording()
        try await choose(model, daysFromNow: -200, length: 6)
        #expect(model.draft.dateProblem == nil)
        #expect(model.record != nil)
    }

    @Test func goingOverTheBalanceNeedsAWrittenReason() async throws {
        let (model, _) = try await recording()
        try await choose(model, daysFromNow: 100, length: 60)
        #expect(model.draft.isOverBalance)
        #expect(model.record == nil)
        model.overrideNote = "Agreed with the manager"
        #expect(model.record?.overrideNote == "Agreed with the manager")
        await model.send()
        #expect(model.write.isSaved)
    }

    @Test func aLostAnswerIsCheckedWithTheSameKey() async throws {
        let (model, signedIn) = try await recording()
        try await choose(model, daysFromNow: 100)
        await signedIn.server.failNext("/team/requests", .answerLost)
        await model.send()
        #expect(model.isLocked)
        await model.write.retry()
        let keys = await signedIn.server.writeKeys
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1)
        #expect(model.write.isSaved)
    }

    @Test func someoneWithOnlyTheirOwnLeaveSeesNobody() async throws {
        let signedIn = try await SignedIn(.employee)
        let model = try await RecordLeaveModel(context: signedIn.context())
        await model.load()
        #expect(model.people.value == nil)
        #expect(model.people.problem?.kind == .denied)
    }

    @Test func aColleaguesHistoryComesAPageAtATime() async throws {
        let (recorder, signedIn) = try await recording()
        try await choose(recorder, daysFromNow: 100)
        await recorder.send()
        let person = try #require(recorder.draft.employeeID)
        let model = try await EmployeeLeaveModel(context: signedIn.context(), person: person)
        await model.load()
        #expect(model.balances.value?.items.isEmpty == false)
        let first = try #require(model.history.value)
        #expect(first.hasMore)
        await signedIn.server.failNext("/employees/", .offline)
        await model.loadMore()
        #expect(model.moreProblem?.kind == .unreachable)
        await model.loadMore()
        let all = try #require(model.history.value)
        #expect(!all.hasMore)
        #expect(all.items.count == 5)
        #expect(Set(all.items.map(\.id)).count == 5)
    }

    @Test func everyLeaveKeyHasEnglishAndArabic() {
        let english = FiveFeatureLocalization.keys(language: .english, table: "Leave")
        #expect(!english.isEmpty)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: "Leave"))
    }
}
