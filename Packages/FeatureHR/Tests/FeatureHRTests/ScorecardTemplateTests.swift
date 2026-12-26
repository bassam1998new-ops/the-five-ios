import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Selected scorecard templates")
struct ScorecardTemplateTests {
    private func form() async throws -> (ScorecardFormModel, PreviewServer) {
        let server = PreviewServer(enabling: ["hiring"])
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(features: [.hiring])
        let model = CandidatesModel(context: context)
        await model.reload()
        let candidate = try #require(model.rows.first)
        await model.open(candidate.id)
        let application = try #require(model.detail.value?.applications.first)
        let form = ScorecardFormModel(candidates: model, candidate: candidate.id, application: application.id)
        await form.load()
        return (form, server)
    }

    @Test func changingTemplatesClearsEveryPriorMarkAndRecommendation() async throws {
        let (form, server) = try await form()
        let templates = try #require(form.templates.value)
        #expect(templates.count == 2 && form.selectedTemplateID == nil && form.draft == nil)
        let first = try #require(templates.first)
        let second = try #require(templates.last)
        form.select(first.id)
        form.scores["communication"] = 4
        form.notes["communication"] = "Old template note"
        form.recommendation = .yes
        #expect(form.draft?.templateID == first.id)
        form.select(second.id)
        #expect(form.scores.isEmpty && form.notes.isEmpty && form.recommendation == nil)
        #expect(form.template?.id == second.id && form.draft == nil)
        form.scores["experience"] = 4
        #expect(form.draft == nil, "An old template key cannot be submitted")
        await form.send()
        #expect(await server.writeKeys.isEmpty)
        form.scores = ["problem_solving": 5]
        #expect(form.draft?.marks == [.init(competency: "problem_solving", score: 5, note: nil)])
        await form.send()
        #expect(form.write.isSaved && form.receiptID != nil)
        #expect(await server.writeKeys.count == 1)
    }

    @Test func invalidScoreAndUnscoredNoteAreNotSilentlySent() async throws {
        let (form, server) = try await form()
        let selected = try #require(form.templates.value?.first)
        form.select(selected.id)
        form.scores["communication"] = 6
        #expect(form.draft == nil)
        form.scores["communication"] = 4
        form.notes["experience"] = "This note needs its own score"
        #expect(form.hasUnscoredNote("experience") && form.draft == nil)
        await form.send()
        #expect(await server.writeKeys.isEmpty)
    }

    @Test func aRevokedApplicationGrantRefusesBeforeWriting() async throws {
        let (form, server) = try await form()
        try form.select(#require(form.templates.value?.first).id)
        form.scores["communication"] = 4
        await server.setReach("pipeline", "team", for: .owner)
        await form.send()
        #expect(form.receiptID == nil && form.scores.isEmpty && !form.mayScore)
        #expect(await server.writeKeys.isEmpty)
    }

    @Test func aFailedTemplateRefreshHoldsTheDraftAndSendsNothing() async throws {
        let (form, server) = try await form()
        try form.select(#require(form.templates.value?.first).id)
        form.scores["communication"] = 4
        await server.failNext("/scorecard-templates", .offline)
        await form.send()
        #expect(form.receiptID == nil && form.scores["communication"] == 4)
        #expect(await server.writeKeys.isEmpty)
        await form.load()
        #expect(form.draft?.marks.count == 1)
        await form.send()
        #expect(form.write.isSaved && form.receiptID != nil)
    }

    @Test func theLostReceiptUsesTheSameKeyAndTheSameSelectedTemplate() async throws {
        let (form, server) = try await form()
        let second = try #require(form.templates.value?.last)
        form.select(second.id)
        form.scores["problem_solving"] = 3
        await server.failNext("/scorecards", .answerLost)
        await form.send()
        let pending = try #require(form.write.unconfirmedDraft)
        #expect(pending.templateID == second.id && form.receiptID == nil)
        try form.select(#require(form.templates.value?.first).id)
        #expect(form.selectedTemplateID == second.id)
        await form.send()
        #expect(form.write.isSaved && form.receiptID != nil)
        let keys = await server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }
}
