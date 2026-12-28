import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Changing a candidate")
struct CandidateChangeTests {
    private struct Opened {
        let candidates: CandidatesModel
        let detail: HiringCandidateDetail
        let server: PreviewServer
    }

    private func opened(_ change: (PreviewServer) async -> Void = { _ in }) async throws -> Opened {
        let server = PreviewServer(enabling: ["hiring"])
        await change(server)
        let signedIn = try await SignedIn(.owner, server: server)
        let candidates = try await CandidatesModel(context: signedIn.context())
        await candidates.reload()
        let id = try #require(candidates.list.value?.candidates.first).id
        await candidates.open(id)
        return try Opened(candidates: candidates, detail: #require(candidates.detail.value), server: server)
    }

    private func form(_ opened: Opened) -> CandidateEditModel {
        CandidateEditModel(
            candidates: opened.candidates, candidate: opened.detail.candidate,
            canEditPay: opened.detail.rights.canEditPay
        )
    }

    @Test func onlyWhatChangedIsSentAndShown() async throws {
        let opened = try await opened()
        let form = form(opened)
        #expect(!form.hasChanges)
        form.title = "  Senior accountant "
        form.company = ""
        form.expectedSalary = "٢١٠٠٠"
        form.currentSalary = ""
        #expect(form.changes.title == "Senior accountant")
        #expect(form.changes.company?.isEmpty == true)
        #expect(form.changes.name == nil)
        #expect(form.changes.removed == [.currentSalary])
        await opened.server.failNext("/candidates/", .answerLost)
        await form.save()
        #expect(form.write.unconfirmedDraft != nil)
        await form.save()
        #expect(form.write.isSaved)
        let saved = try #require(opened.candidates.detail.value?.candidate)
        #expect(saved.title == "Senior accountant")
        #expect(saved.company == nil)
        #expect(saved.expectedSalary == 21000)
        #expect(saved.currentSalary == nil)
    }

    @Test func aMissingNameOrABadAmountIsNotSent() async throws {
        let form = try await form(opened())
        form.name = " "
        form.expectedSalary = "about twenty"
        await form.save()
        #expect(form.error(.name) == "edit.error.name")
        #expect(form.error(.expectedSalary) == "form.error.number")
        #expect(!form.write.isSaved)
    }

    @Test func archivingMovesThemToTheArchivedListAndBack() async throws {
        let opened = try await opened()
        let candidates = opened.candidates
        let id = opened.detail.candidate.id
        let record = CandidateRecordModel(candidates: candidates, candidate: id)
        await candidates.askForArchived()
        #expect(candidates.seesArchived)
        await record.setArchived(true)
        #expect(record.archive.isSaved)
        #expect(candidates.detail.value?.candidate.isArchived == true)
        #expect(!candidates.rows.contains { $0.id == id })
        candidates.showsArchived = true
        await candidates.reload()
        #expect(candidates.rows.contains { $0.id == id })
        await record.setArchived(false)
        #expect(candidates.detail.value?.candidate.isArchived == false)
    }

    @Test func whatTheServerRefusesIsNotOffered() async throws {
        let opened = try await opened { server in
            await server.setReach("archive", "none", for: .owner)
            await server.setReach("payroll", "none", for: .owner)
        }
        #expect(opened.detail.rights.canEdit)
        #expect(!opened.detail.rights.canArchive)
        #expect(!opened.detail.rights.canEditPay)
        await opened.candidates.askForArchived()
        #expect(!opened.candidates.seesArchived)
        #expect(opened.candidates.list.value != nil)
    }

    @Test func anOutcomeIsOnlyOfferedWhenTheServerAllowsIt() async throws {
        for (reach, allowed) in [("all", true), ("team", false)] {
            let opened = try await opened { server in
                await server.setReach("pipeline", reach, for: .owner)
            }
            let list = await opened.candidates.api.hiringInterviews(opened.candidates.scope)
            let interview = try #require(try list.get().interviews.first { $0.status == .scheduled })
            #expect(interview.canRecordOutcome == allowed)
            #expect(interview.canReschedule && interview.canCancel)
        }
    }

    @Test func aScorecardIsFilledFromTheTemplateAndSentOnce() async throws {
        let opened = try await opened()
        let application = try #require(opened.detail.applications.first)
        #expect(application.canScore)
        let form = ScorecardFormModel(
            candidates: opened.candidates, candidate: opened.detail.candidate.id, application: application.id
        )
        await form.load()
        try form.select(#require(form.templates.value?.first).id)
        let competencies = try #require(form.template?.competencies)
        #expect(form.draft == nil)
        form.scores[competencies[0].key] = 5
        form.notes[competencies[0].key] = "  Explains clearly. "
        form.recommendation = .strongYes
        #expect(form.scored == 1)
        #expect(form.draft?.marks == [.init(competency: competencies[0].key, score: 5, note: "Explains clearly.")])
        await opened.server.failNext("/scorecards", .answerLost)
        await form.send()
        #expect(form.write.unconfirmedDraft != nil)
        await form.send()
        #expect(form.write.isSaved)
        let cards = await opened.candidates.api.applicationScorecards(
            opened.candidates.scope, application: application.id
        )
        #expect(try cards.get().filter(\.isMine).count == 1)
    }

    @Test func aNoteThatIsTooLongHoldsTheCardBack() async throws {
        let opened = try await opened()
        let application = try #require(opened.detail.applications.first)
        let form = ScorecardFormModel(
            candidates: opened.candidates, candidate: opened.detail.candidate.id, application: application.id
        )
        await form.load()
        try form.select(#require(form.templates.value?.first).id)
        let key = try #require(form.template?.competencies.first?.key)
        form.scores[key] = 3
        form.notes[key] = String(repeating: "a", count: ScorecardDraft.noteLimit + 1)
        #expect(form.isTooLong(key))
        #expect(form.draft == nil)
    }
}
