import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

extension ApplicationInterviewsTests {
    @Test func anotherEntryCannotReplaceAnUnconfirmedWriteAndRetriesItsOriginalKey() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let global = CandidatesModel(context: setup.parent.interviews.context).interviews
        await global.reload()
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        let draft = ApplicationInterviewDraft(row, change: .completed)
        await setup.model.submit(draft)
        let intent = try #require(setup.model.intent(row.id))
        #expect(global.intent(row.id) === intent)
        #expect(intent.write.unconfirmedDraft == draft)
        let old = try #require(global.interview(row.id))
        #expect(!global.form(rescheduling: old).canSave)
        let blocked = await global.change(ApplicationInterviewDraft(old, change: .cancel))
        #expect(!blocked)
        #expect(await setup.signedIn.server.writeKeys.count == 1)
        #expect(await global.retry(row.id))
        #expect(intent.notice == .confirmed && global.interview(row.id)?.status == .completed)
        let keys = await setup.signedIn.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        await setup.model.load()
        #expect(setup.model.interview(row.id)?.status == .completed)
    }

    @Test func aCheckingIntentBlocksConcurrentEntryAndRetirementPreventsLateSend() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let global = CandidatesModel(context: setup.parent.interviews.context).interviews
        await global.reload()
        let intent = try #require(setup.store.entry(row.id, context: setup.parent.interviews.context))
        let gate = InterviewVerificationGate()
        let original = ApplicationInterviewDraft(row, change: .completed)
        let running = Task { await intent.submit(
            original,
            selection: setup.model.selection,
            context: setup.parent.context
        ) { _ in
            await gate.hold()
            return .success(row)
        } }
        await gate.waitUntilHeld()
        #expect(intent.isLocked)
        let competing = try #require(global.interview(row.id))
        let blocked = await global.change(ApplicationInterviewDraft(competing, change: .cancel))
        #expect(!blocked)
        #expect(await setup.signedIn.server.writeKeys.isEmpty)
        setup.owner.retire()
        gate.finish()
        let confirmed = await running.value
        #expect(!confirmed && intent.isRetired)
        #expect(await setup.signedIn.server.writeKeys.isEmpty)
    }

    @Test func globalRetryCannotBypassTheOriginalContextualCandidateAdmission() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let global = CandidatesModel(context: setup.parent.interviews.context).interviews
        await global.reload()
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        await setup.model.submit(ApplicationInterviewDraft(row, change: .completed))
        await setup.signedIn.server.setReach("candidates", "none", for: .owner)
        await setup.signedIn.server.setReach("pipeline", "none", for: .owner)
        await global.retry(row.id)
        #expect(setup.model.intent(row.id)?.write.unconfirmedDraft != nil)
        #expect(await setup.signedIn.server.writeKeys.count == 1)
    }

    @Test(arguments: [true, false])
    func contextualRetryRequiresTheRetainedCandidateRoleAndApplication(mismatchCandidate: Bool) async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let intent = try #require(setup.store.entry(row.id, context: setup.parent.interviews.context))
        let draft = ApplicationInterviewDraft(row, change: .completed)
        let exact = setup.model.selection
        let wrongApplication = ApplicationInterviewSelection(
            candidateID: exact.candidateID, roleID: exact.roleID, applicationID: UUID()
        )
        // A different application cannot even establish a pending write for this interview.
        let invalid = await intent
            .submit(draft, selection: wrongApplication, context: setup.parent.context) { _ in .success(row) }
        #expect(!invalid && intent.write.unconfirmedDraft == nil)
        #expect(await setup.signedIn.server.writeKeys.isEmpty)

        // Inject the retained mismatched review in the synthetic owner. A current authorized row alone
        // is not sufficient to retry the other review, even when the application UUID is identical.
        let retained = ApplicationInterviewSelection(
            candidateID: mismatchCandidate ? UUID() : exact.candidateID,
            roleID: mismatchCandidate ? exact.roleID : UUID(), applicationID: exact.applicationID
        )
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        let result = await intent
            .submit(draft, selection: retained, context: setup.parent.context) { _ in .success(row) }
        #expect(!result && intent.requiredSelection == retained && intent.write.unconfirmedDraft == draft)
        let before = await setup.signedIn.server.requests.count
        #expect(!setup.model.canRetry(row.id))
        await setup.model.retry(row.id)
        #expect(await setup.signedIn.server.requests.count == before)
        #expect(await setup.signedIn.server.writeKeys.count == 1)
        #expect(intent.requiredSelection == retained && intent.write.unconfirmedDraft == draft)
    }

    @Test func retainedRescheduleFormHidesProtectedFieldsAndCannotSendAfterOwnerRetires() async throws {
        let setup = try await setup()
        let global = CandidatesModel(context: setup.parent.interviews.context).interviews
        await global.reload()
        let row = try #require(global.upcoming().first { $0.canReschedule })
        let retained = global.form(rescheduling: row)
        retained.startsAt = Date().addingTimeInterval(2 * 86400)
        let creation = global.form(for: .init())
        #expect(!retained.isRetiredReschedule && retained.canSave && !creation.isRetiredReschedule)
        setup.owner.retire()
        #expect(retained.isRetiredReschedule && !retained.canSave)
        #expect(!creation.isRetiredReschedule)
        let before = await setup.signedIn.server.writeKeys.count
        await retained.save()
        await retained.retryUpdate()
        #expect(await setup.signedIn.server.writeKeys.count == before)
    }

    @Test func oneUnconfirmedInterviewDoesNotLockAnotherOrPretendObservationIsAReceipt() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let future = try #require(setup.model.snapshot?.rows.first {
            $0.status == .scheduled && $0.startsAt.map { $0 > Date() } == true
        })
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .answerLost)
        await setup.model.submit(ApplicationInterviewDraft(row, change: .noShow))
        await setup.model.retry(row.id)
        #expect(setup.model.intent(row.id)?.notice == .observed && setup.model.isLocked(row.id))
        #expect(setup.model.intent(row.id)?.write.isSaved == false)
        let draft = ApplicationInterviewDraft(future, change: .cancel)
        #expect(setup.model.allows(draft))
        await setup.model.submit(draft)
        #expect(setup.model.intent(future.id)?.notice == .confirmed)
        #expect(setup.model.intent(row.id)?.write.unconfirmedDraft != nil)
        #expect(await setup.signedIn.server.writeKeys.count == 2)
    }

    @Test func sharedIntentOnAnUnloadedPageIsNotAFalseEmptyOrGlobalLock() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        await setup.model.submit(ApplicationInterviewDraft(row, change: .completed))
        let reopened = ApplicationInterviewsModel(
            context: setup.parent.interviews.context, selection: setup.model.selection, pageSize: 1
        )
        await reopened.load()
        #expect(reopened.snapshot?.rows.count == 1 && reopened.interview(row.id) == nil)
        #expect(reopened.hasUnloadedIntent)
        await reopened.more()
        #expect(reopened.interview(row.id) != nil && !reopened.hasUnloadedIntent)
        #expect(reopened.intent(row.id)?.write.unconfirmedDraft != nil)
    }

    @Test func authorityOrSpaceChangeRetiresSharedPendingIntentAndOldDisplay() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        await setup.model.submit(ApplicationInterviewDraft(row, change: .completed))
        let intent = try #require(setup.model.intent(row.id))
        let same = setup.owner.store(scope: setup.signedIn.scope, authorityRevision: setup.revision,
                                     space: .management, isCurrent: true)
        #expect(same === setup.store && intent.write.unconfirmedDraft != nil)
        let next = setup.owner.store(scope: setup.signedIn.scope, authorityRevision: setup.revision + 1,
                                     space: .management, isCurrent: true)
        #expect(next !== same && same.isRetired && intent.isRetired)
        #expect(intent.write.unconfirmedDraft == nil && setup.model.snapshot == nil)
        await setup.model.retry(row.id)
        #expect(await setup.signedIn.server.writeKeys.count == 1)
        let employee = setup.owner.store(scope: setup.signedIn.scope, authorityRevision: setup.revision + 1,
                                         space: .employee, isCurrent: true)
        #expect(next.isRetired && !employee.admits(setup.parent.interviews.context))
    }

    @Test func departingOldPageCannotEraseNewNavigationLease() async throws {
        let setup = try await setup()
        let history = UUID()
        let detail = UUID()
        await setup.model.activate(owner: history)
        await setup.model.activate(owner: detail)
        setup.model.deactivate(owner: history)
        #expect(setup.model.snapshot != nil)
        setup.model.deactivate(owner: detail)
        #expect(setup.model.snapshot == nil)
    }
}

@MainActor
private final class InterviewVerificationGate {
    private var release: CheckedContinuation<Void, Never>?
    private var listeners: [CheckedContinuation<Void, Never>] = []

    func hold() async {
        await withCheckedContinuation { continuation in
            release = continuation
            listeners.forEach { $0.resume() }
            listeners.removeAll()
        }
    }

    func waitUntilHeld() async {
        if release != nil { return }
        await withCheckedContinuation { listeners.append($0) }
    }

    func finish() {
        release?.resume()
        release = nil
    }
}
