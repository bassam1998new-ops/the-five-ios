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
    }

    private func setup(pageSize: Int = 50) async throws -> Setup {
        let server = PreviewServer(enabling: ["hiring", "application-interviews-fixture"])
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(
            features: [.hiring], destinations: [.management(.candidates), .management(.calendar)]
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
        return Setup(signedIn: signedIn, parent: parent, candidate: candidate, application: application, model: model)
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
        #expect(setup.model.notice == .confirmed)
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
        #expect(setup.model.notice == .changed)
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
        #expect(setup.model.notice == .changed)
        #expect(await setup.signedIn.server.writeKeys.count == before)
    }

    @Test func unconfirmedSendCanRetryOnlyItsOriginalKeyWhileCurrent() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .offline)
        let draft = ApplicationInterviewDraft(row, change: .completed)
        await setup.model.submit(draft)
        #expect(setup.model.write.unconfirmedDraft == draft)
        setup.model.pause()
        #expect(setup.model.snapshot == nil && setup.model.write.unconfirmedDraft == draft)
        await setup.model.load()
        await setup.model.retry()
        #expect(setup.model.notice == .confirmed)
        let keys = await setup.signedIn.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func aMatchingCurrentOutcomeIsNotAReceiptAndIsNotResent() async throws {
        let setup = try await setup()
        let row = try scheduledPast(setup.model)
        let path = "/v1/hiring/interviews/" + row.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .answerLost)
        await setup.model.submit(ApplicationInterviewDraft(row, change: .noShow))
        #expect(setup.model.write.unconfirmedDraft != nil)
        await setup.model.retry()
        #expect(setup.model.notice == .observed)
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
        form.place = "https://name:password@meet.example.invalid"
        #expect(form.draft == nil)
        form.place = "https://meet.example.invalid/synthetic"
        form.start = Date().addingTimeInterval(7 * 86400)
        form.duration = 45
        let draft = try #require(form.draft)
        await setup.model.submit(draft)
        let saved = try #require(setup.model.interview(row.id))
        #expect(setup.model.notice == .confirmed)
        #expect(draft.change.isApplied(to: saved))
        #expect(await setup.signedIn.server.writeKeys.count == 1)
    }

    @Test func revokedCalendarReadRetiresScopeAndNoOldRecordRemains() async throws {
        let setup = try await setup()
        #expect(setup.model.snapshot != nil)
        await setup.signedIn.server.setReach("calendar", "none", for: .owner)
        await setup.model.load()
        #expect(setup.model.phase == .failed(APIProblem(.denied)))
        #expect(setup.model.snapshot == nil && setup.model.write.unconfirmedDraft == nil)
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
