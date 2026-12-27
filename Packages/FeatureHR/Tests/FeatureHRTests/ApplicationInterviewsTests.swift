import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("An application's interview history and reviewed changes")
struct ApplicationInterviewsTests {
    private struct Setup {
        let signedIn: SignedIn
        let parent: CandidatesModel
        let candidate: UUID
        let application: HiringApplication
        let model: ApplicationInterviewsModel
        let owner: InterviewIntentStoreOwner
        let store: InterviewIntentStore
        let revision: Int
    }

    private func setup(pageSize: Int = 50) async throws -> Setup {
        let server = PreviewServer(enabling: ["hiring", "application-interviews-fixture"])
        let signedIn = try await SignedIn(.owner, server: server)
        let authority = try #require(await signedIn.session.authority(for: signedIn.scope))
        let owner = InterviewIntentStoreOwner()
        let store = owner.store(
            scope: signedIn.scope,
            authorityRevision: authority.revision,
            space: .management,
            isCurrent: true
        )
        let context = try await signedIn.context(
            features: [.hiring], destinations: [.management(.candidates), .management(.hiringPipeline)],
            space: .management, interviewIntentStore: store
        )
        let parent = CandidatesModel(context: context)
        let list = try await signedIn.api.hiringCandidates(signedIn.scope).get()
        let candidate = try #require(list.candidates.first).id
        let detail = try await signedIn.api.hiringCandidate(signedIn.scope, id: candidate).get()
        let application = try #require(detail.applications.first)
        let selection = ApplicationInterviewSelection(
            candidateID: candidate, roleID: application.roleID, applicationID: application.id
        )
        let model = ApplicationInterviewsModel(context: context, selection: selection, pageSize: pageSize)
        await model.load()
        return Setup(signedIn: signedIn, parent: parent, candidate: candidate, application: application, model: model,
                     owner: owner, store: store, revision: authority.revision)
    }

    private func scheduledPast(_ model: ApplicationInterviewsModel) throws -> HiringInterview {
        try #require(model.snapshot?.rows.first {
            $0.status == .scheduled && $0.startsAt.map { $0 < Date() } == true
        })
    }

    @Test func historyPaginatesOnlyTheChosenApplication() async throws {
        let setup = try await setup(pageSize: 2)
        #expect(setup.model.snapshot?.rows.count == 2)
        #expect(setup.model.snapshot?.total == 3)
        await setup.model.more()
        let rows = try #require(setup.model.snapshot?.rows)
        #expect(rows.count == 3 && rows.allSatisfy { $0.applicationID == setup.application.id })
        #expect(Set(rows.map(\.id)).count == 3)
        #expect(await setup.signedIn.server.writeKeys.isEmpty)
    }

    @Test func aWrongRoleDoesNotEvenRequestInterviews() async throws {
        let setup = try await setup()
        let context = setup.parent.interviews.context
        let wrong = ApplicationInterviewsModel(context: context, selection: .init(
            candidateID: setup.candidate, roleID: UUID(), applicationID: setup.application.id
        ))
        let before = await setup.signedIn.server.requests.count
        await wrong.load()
        #expect(wrong.phase == .failed(APIProblem(.notFound)))
        let requests = await setup.signedIn.server.requests
        #expect(requests.dropFirst(before).allSatisfy { !$0.contains("/hiring/interviews") })
    }

    @Test func aReviewedOutcomeUsesTheExactRowAndServerReceipt() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let draft = ApplicationInterviewDraft(row, change: .completed)
        #expect(setup.model.allows(draft))
        await setup.model.submit(draft)
        #expect(setup.model.intent(row.id)?.notice == .confirmed)
        #expect(setup.model.interview(row.id)?.status == .completed)
        #expect(await setup.signedIn.server.writeKeys.count == 1)
    }

    @Test func lostOutcomeAuthorityAndStaleReviewNeverSend() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let draft = ApplicationInterviewDraft(row, change: .noShow)
        #expect(setup.model.allows(draft))
        await setup.signedIn.server.setReach("pipeline", "none", for: .owner)
        await setup.model.submit(draft)
        #expect(setup.model.intent(row.id)?.notice == .changed)
        #expect(await setup.signedIn.server.writeKeys.isEmpty)

        await setup.signedIn.server.setReach("pipeline", "all", for: .owner)
        await setup.model.load()
        let current = try scheduledPast(setup.model)
        let moved = Date().addingTimeInterval(2 * 86400)
        _ = try await setup.signedIn.api.updateHiringInterview(
            setup.signedIn.scope, id: current.id,
            .reschedule(startsAt: moved, endsAt: moved.addingTimeInterval(3600), locationOrLink: "")
        ).get()
        let before = await setup.signedIn.server.writeKeys.count
        await setup.model.submit(ApplicationInterviewDraft(current, change: .cancel))
        #expect(setup.model.intent(current.id)?.notice == .changed)
        #expect(await setup.signedIn.server.writeKeys.count == before)
    }

    @Test func unconfirmedSendCanRetryOnlyItsOriginalKeyWhileCurrent() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        let draft = ApplicationInterviewDraft(row, change: .completed)
        await setup.model.submit(draft)
        #expect(setup.model.intent(row.id)?.write.unconfirmedDraft == draft)
        setup.model.pause()
        #expect(setup.model.snapshot == nil && setup.model.intent(row.id)?.write.unconfirmedDraft == draft)
        await setup.model.load()
        await setup.model.retry(row.id)
        #expect(setup.model.intent(row.id)?.notice == .confirmed)
        let keys = await setup.signedIn.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func aMatchingCurrentOutcomeIsNotAReceiptAndIsNotResent() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .answerLost)
        await setup.model.submit(ApplicationInterviewDraft(row, change: .noShow))
        #expect(setup.model.intent(row.id)?.write.unconfirmedDraft != nil)
        await setup.model.retry(row.id)
        #expect(setup.model.intent(row.id)?.notice == .observed)
        #expect(setup.model.interview(row.id)?.status == .noShow)
        #expect(await setup.signedIn.server.writeKeys.count == 1)
    }

    @Test func rescheduleRequiresValidTimeAndSecurePlaceThenReadsBack() async throws {
        let setup = try await setup()
        let row = try #require(setup.model.snapshot?.rows.first {
            $0.status == .scheduled && $0.startsAt.map { $0 > Date() } == true
        })
        let form = ApplicationInterviewTimeDraft(row)
        form.place = "http://meet.example.invalid"
        #expect(form.draft == nil)
        var embeddedUserInfo = URLComponents()
        embeddedUserInfo.scheme = "https"
        embeddedUserInfo.host = "meet.example.invalid"
        embeddedUserInfo.user = "sample-user"
        embeddedUserInfo.password = "sample-password"
        form.place = try #require(embeddedUserInfo.url?.absoluteString)
        #expect(form.draft == nil)
        form.place = "https://meet.example.invalid/synthetic"
        form.start = Date().addingTimeInterval(7 * 86400)
        form.duration = 45
        let draft = try #require(form.draft)
        await setup.model.submit(draft)
        let saved = try #require(setup.model.interview(row.id))
        #expect(setup.model.intent(row.id)?.notice == .confirmed)
        #expect(draft.change.isApplied(to: saved))
        #expect(await setup.signedIn.server.writeKeys.count == 1)
    }

    @Test func revokedCalendarReadRetiresScopeAndNoOldRecordRemains() async throws {
        let setup = try await setup()
        #expect(setup.model.snapshot != nil)
        await setup.signedIn.server.setReach("calendar", "none", for: .owner)
        await setup.model.load()
        #expect(setup.model.phase == .failed(APIProblem(.denied)))
        #expect(setup.model.snapshot == nil)
        #expect(await setup.signedIn.server.writeKeys.isEmpty)
    }

    @Test func pauseRetainsOnlyTheSameApplicationModelInTheWorkspace() async throws {
        let setup = try await setup()
        let first = setup.parent.applicationInterviewHistory(candidate: setup.candidate, application: setup.application)
        await first.load()
        first.pause()
        let second = setup.parent.applicationInterviewHistory(
            candidate: setup.candidate,
            application: setup.application
        )
        #expect(first === second && second.snapshot == nil)
        await second.load()
        #expect(second.snapshot != nil)
        await setup.parent.tell(APIProblem(.signedOut))
        #expect(second.snapshot == nil && setup.parent.applicationInterviewModels.isEmpty)
    }
}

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
