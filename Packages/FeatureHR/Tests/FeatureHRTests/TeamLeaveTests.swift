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

    @Test func changingColleagueWithTheSameYearAndDatesClearsBothProofsAndOverride() async throws {
        let (model, signedIn) = try await recording()
        try await choose(model, daysFromNow: 100, length: 60)
        #expect(model.draft.isOverBalance)
        model.draft.reason = "Note for the first colleague"
        model.overrideNote = "Reason for the first colleague"
        let old = try #require(model.review)
        #expect(old.record.leave.reason == "Note for the first colleague")
        let first = try #require(model.draft.employeeID)
        let second = try #require(model.people.value?.recordable.first { $0.id != first }).id
        #expect(model.draft.balance != nil && model.draft.workdays != nil)

        model.draft.employeeID = second
        #expect(model.draft.start.key == old.record.leave.startDate && model.draft.end.key == old.record.leave.endDate)
        #expect(model.draft.workdays == nil && model.draft.balance == nil)
        #expect(model.draft.balances.value == nil && !model.draft.hasCurrentBalances)
        #expect(!model.isOverBalance && model.overrideNote.isEmpty && model.record == nil)
        #expect(model.draft.reason.isEmpty)
        await model.send(reviewed: old)
        #expect(await signedIn.server.writeKeys.isEmpty)

        await model.draft.loadQuote(debounce: .zero)
        await model.draft.loadBalances()
        #expect(model.draft.hasCurrentBalances && model.draft.balance != nil)
        if model.isOverBalance { model.overrideNote = "Reason for the second colleague" }
        let current = try #require(model.review)
        #expect(current.record.employeeID == second && current != old)
        #expect(current.record.leave.reason == nil)
        // Even after B has fresh proof, the original A confirmation cannot dispatch B.
        await model.send(reviewed: old)
        #expect(await signedIn.server.writeKeys.isEmpty)
        await model.send(reviewed: current)
        #expect(model.write.isSaved)
        #expect(await signedIn.server.writeKeys.count == 1)
    }

    @Test func lateFirstColleagueAnswersCannotRepairTheSecondColleaguesFailedReads() async throws {
        let (model, signedIn) = try await recording()
        try await choose(model, daysFromNow: 100, length: 6)
        let first = try #require(model.draft.employeeID)
        let second = try #require(model.people.value?.recordable.first { $0.id != first }).id
        let workdaysHold = PreviewResponseHold()
        let balancesHold = PreviewResponseHold()
        await signedIn.server.failNext("/v1/leave/team/workdays", .held(workdaysHold))
        await signedIn.server.failNext("/v1/leave/team/balances", .held(balancesHold))
        let counting = Task { await model.draft.loadQuote(debounce: .zero) }
        let balancing = Task { await model.draft.loadBalances() }
        defer {
            counting.cancel()
            balancing.cancel()
            Task {
                await workdaysHold.release()
                await balancesHold.release()
            }
        }
        #expect(await workdaysHold.waitForArrival())
        #expect(await balancesHold.waitForArrival())

        model.draft.employeeID = second
        await signedIn.server.failNext("/v1/leave/team/workdays", .offline)
        await signedIn.server.failNext("/v1/leave/team/balances", .offline)
        await model.draft.loadQuote(debounce: .zero)
        await model.draft.loadBalances()
        #expect(model.draft.workdays == nil && model.balanceProblem?.kind == .unreachable)
        #expect(model.draft.balance == nil && model.record == nil)

        await workdaysHold.release()
        await balancesHold.release()
        await counting.value
        await balancing.value
        #expect(model.draft.employeeID == second && model.draft.workdays == nil)
        #expect(model.draft.balance == nil && model.draft.balances.value == nil && !model.draft.hasCurrentBalances)
        #expect(model.balanceProblem?.kind == .unreachable && model.record == nil)
        await model.send()
        #expect(await signedIn.server.writeKeys.isEmpty)
    }

    @Test func sameSubjectYearChangesAndAbaSelectionRequireNewProof() async throws {
        let (model, signedIn) = try await recording()
        try await choose(model, daysFromNow: 100, length: 6)
        let old = try #require(model.review)
        let first = try #require(model.draft.employeeID)
        let second = try #require(model.people.value?.recordable.first { $0.id != first }).id
        model.draft.employeeID = second
        model.draft.employeeID = first
        #expect(model.draft.workdays == nil && model.draft.balance == nil && model.record == nil)
        await model.draft.loadQuote(debounce: .zero)
        await model.draft.loadBalances()
        #expect(model.review?.record == old.record && model.review?.stamp != old.stamp)
        await model.send(reviewed: old)
        #expect(await signedIn.server.writeKeys.isEmpty)

        model.draft.start = model.draft.start.adding(days: 370)
        #expect(model.draft.workdays == nil && model.draft.balance == nil)
        #expect(model.draft.balances.value == nil && model.record == nil)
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

    @Test func someoneTheServerDoesNotLetBeRecordedForIsNotOffered() async throws {
        let server = PreviewServer()
        // Team leave without People records: the list is read, nobody may be written down.
        await server.setReach("people", "none", for: .lead)
        let signedIn = try await SignedIn(.lead, server: server)
        let model = try await RecordLeaveModel(context: signedIn.context())
        await model.load()
        let team = try #require(model.people.value)
        #expect(!team.people.isEmpty)
        #expect(team.people.allSatisfy { !$0.canRecord })
        #expect(team.recordable.isEmpty)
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
        #expect(all.items.count == 6)
        #expect(Set(all.items.map(\.id)).count == 6)
    }

    private struct Upcoming {
        let model: EmployeeLeaveModel
        let server: PreviewServer
        let id: UUID
    }

    private func upcomingApproval() async throws -> Upcoming {
        let signedIn = try await SignedIn(.owner)
        let team = try await RecordLeaveModel(context: signedIn.context())
        await team.load()
        let person = try #require(team.people.value?.people.first).id
        let model = try await EmployeeLeaveModel(context: signedIn.context(), person: person)
        await model.load()
        while model.history.value?.hasMore == true {
            await model.loadMore()
        }
        let item = try #require(model.history.value?.items.first { $0.canUndo })
        return Upcoming(model: model, server: signedIn.server, id: item.id)
    }

    @Test func takingBackAnApprovalNeedsANote() async throws {
        let upcoming = try await upcomingApproval()
        let (model, id) = (upcoming.model, upcoming.id)
        await model.undo(id, note: "   ")
        #expect(await upcoming.server.writeKeys.isEmpty)
        await model.undo(id, note: "Project moved")
        #expect(model.write.isSaved)
        await model.loadMore()
        let row = model.history.value?.items.first { $0.id == id }
        #expect(row.map { $0.request.status } != .approved)
    }

    @Test func aLostUndoIsCheckedWithTheSameKey() async throws {
        let upcoming = try await upcomingApproval()
        let (model, id) = (upcoming.model, upcoming.id)
        await upcoming.server.failNext("/unapprove", .answerLost)
        await model.undo(id, note: "Project moved")
        #expect(model.write.unconfirmedDraft != nil)
        await model.undo(id, note: "Something else")
        #expect(model.write.isSaved)
        let keys = await upcoming.server.writeKeys
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1)
    }

    @Test func theTeamListTakesBackAnApprovalItIsAllowedTo() async throws {
        let signedIn = try await SignedIn(.owner)
        let model = try await ApprovalsModel(source: .teamLeave, context: signedIn.context())
        await model.reload()
        let pending = try #require(model.rows.first { $0.canDecide })
        #expect(model.rows.allSatisfy { !canUndo($0) || !$0.canDecide })
        await model.decide(pending.id, .approve)
        #expect(model.item(pending.id).map(canUndo) == true)
        model.status = .approved
        await model.reload(fresh: true)
        await model.withdraw(pending.id.id, note: "Project moved")
        #expect(model.withdrawal.isSaved)
        #expect(model.notice == .withdrawn(pending.id))
        #expect(model.item(pending.id) == nil)
        model.status = nil
        await model.reload(fresh: true)
        #expect(model.item(pending.id).map(canUndo) == false)
    }

    private func canUndo(_ item: ApprovalItem) -> Bool {
        if case let .leave(request) = item {
            return request.canUndo
        }
        return false
    }

    @Test func everyLeaveKeyHasEnglishAndArabic() {
        let english = FiveFeatureLocalization.keys(language: .english, table: "Leave")
        #expect(!english.isEmpty)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: "Leave"))
    }
}
