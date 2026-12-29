import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Support ticket reviewed creation")
struct SupportReceiptTests {
    private func setup(retirement: HRFeatureRetirement? = nil) async throws -> (
        SupportModel, PreviewServer
    ) {
        let server = PreviewServer(enabling: ["support"])
        let person = try await SignedIn(.lead, server: server)
        let base = try await person.context(features: [.support])
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: base.space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations, features: base.features,
            language: base.language, open: { _ in }, report: { _ in }, account: base.account,
            retirement: retirement ?? HRFeatureRetirement()
        )
        let model = SupportModel(context: context)
        await model.load()
        try #require(model.tickets.value?.tickets.isEmpty == true)
        return (model, server)
    }

    private func sendWithLostAnswer(_ model: SupportModel, _ server: PreviewServer) async throws -> SupportFormModel {
        let form = try #require(model.formForNewTicket())
        form.subject = "   Synthetic ticket   "
        form.body = "The synthetic support screen did not open."
        form.kind = .question
        form.severity = .high
        await server.failNext("/v1/support/tickets", .answerLost)
        #expect(await !form.save())
        try #require(form.write.phase == .unconfirmed && form.write.canRetryReviewed)
        return form
    }

    private func displayedDraft(_ form: SupportFormModel) -> SupportRequest {
        SupportRequest(subject: form.subject, body: form.body, kind: form.kind, severity: form.severity)
    }

    private func attemptAllEdits(_ form: SupportFormModel) {
        form.subject = "Unreviewed different subject"
        form.body = "Different description never submitted."
        form.kind = .improvement
        form.severity = .low
    }

    private func verifyRefusedDraftRemainsEditable(_ model: SupportModel) async throws {
        let form = try #require(model.formForNewTicket())
        form.subject = "Synthetic invalid draft"
        #expect(await !form.save())
        #expect(form.write.problem?.kind == .invalid)
        attemptAllEdits(form)
        #expect(form.subject == "Unreviewed different subject")
        #expect(form.body == "Different description never submitted.")
        #expect(form.kind == .improvement && form.severity == .low)
        model.dismissForm(form)
    }

    private func verifySendingAndCompletedDraftsStayLocked(
        _ form: SupportFormModel, _ server: PreviewServer
    ) async throws {
        form.subject = "Another deliberate ticket"
        form.body = "A separate explicitly submitted synthetic request."
        let nextDraft = displayedDraft(form)
        let held = PreviewResponseHold()
        await server.failNext("/v1/support/tickets", .held(held))
        let saving = Task { await form.save() }
        defer {
            saving.cancel()
            Task { await held.release() }
        }
        try #require(await held.waitForArrival())
        #expect(form.isSending)
        attemptAllEdits(form)
        #expect(displayedDraft(form) == nextDraft && form.request == nextDraft)
        await held.release()
        #expect(await saving.value)
        attemptAllEdits(form)
        #expect(displayedDraft(form) == nextDraft && form.request == nextDraft)
        #expect(await !form.save())
    }

    @Test func dismissedUnknownTicketReopensTheExactIntentAndAConfirmedNextActionGetsANewKey() async throws {
        let (model, server) = try await setup()
        try await verifyRefusedDraftRemainsEditable(model)
        let previousKeys = await server.writeKeys
        #expect(previousKeys.count == 1)
        let form = try await sendWithLostAnswer(model, server)
        let original = form.request
        let displayed = displayedDraft(form)
        #expect(model.hasUnconfirmedTicket && model.currentForm === form)
        #expect(model.tickets.value?.tickets.map(\.subject) == [original.subject])
        model.dismissForm(form)
        let reopened = try #require(model.formForNewTicket())
        #expect(reopened === form && reopened.request == original)
        #expect(reopened.hasPendingAction && reopened.write.canRetryReviewed)
        // A delayed UI edit must not even change the disabled fields displayed for the original request.
        attemptAllEdits(reopened)
        #expect(reopened.request == original && displayedDraft(reopened) == displayed)
        let before = await server.requests
        #expect(await !reopened.save())
        #expect(await server.requests == before)
        await reopened.write.retryReviewed()
        #expect(reopened.write.savedEarlier && !reopened.hasPendingAction)
        attemptAllEdits(reopened)
        #expect(reopened.request == original && displayedDraft(reopened) == displayed)
        let tickets = try #require(model.tickets.value?.tickets)
        #expect(tickets.count == 1 && tickets.first?.subject == original.subject && tickets.first?.body == original
            .body)
        let originalKeys = await server.writeKeys
        let reviewedKeys = Array(originalKeys.dropFirst(previousKeys.count))
        #expect(reviewedKeys.count == 2 && Set(reviewedKeys).count == 1)
        #expect(reviewedKeys.first != previousKeys.first)
        #expect(await !reopened.save())

        model.dismissForm(reopened)
        #expect(model.currentForm == nil && !reopened.isAdmitted)
        attemptAllEdits(reopened)
        #expect(reopened.subject.isEmpty && reopened.body.isEmpty && reopened.kind == .bug)
        #expect(reopened.severity == .normal)
        let next = try #require(model.formForNewTicket())
        #expect(next !== reopened && next.subject.isEmpty && next.body.isEmpty)
        try await verifySendingAndCompletedDraftsStayLocked(next, server)
        let keys = await server.writeKeys
        #expect(keys.count == originalKeys.count + 1 && keys.last != originalKeys.last)
        #expect(model.tickets.value?.tickets.count == 2)
        model.dismissForm(next)
        #expect(model.currentForm == nil && !next.isAdmitted)
    }

    @Test func aConflictingKeyCannotDiscardAnUnconfirmedTicketOrStartANewOne() async throws {
        let (model, server) = try await setup()
        let form = try await sendWithLostAnswer(model, server)
        await server.failNext("/v1/support/tickets", .refused(status: 409, code: "idempotency_conflict"))
        await form.write.retryReviewed()
        #expect(form.write.phase == .unconfirmed && form.write.canRetryReviewed && !form.write.savedEarlier)
        model.dismissForm(form)
        #expect(model.formForNewTicket() === form)
        let before = await server.requests
        #expect(await !form.save())
        #expect(await server.requests == before)
        let keys = await server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        #expect(model.tickets.value?.tickets.count == 1)
    }

    @Test func retiredSupportScopeCannotRetryTheOldCreationOrKeepItsPrivateDraft() async throws {
        let retirement = HRFeatureRetirement()
        let (model, server) = try await setup(retirement: retirement)
        let form = try await sendWithLostAnswer(model, server)
        model.dismissForm(form)
        retirement.retire()
        #expect(model.currentForm == nil && model.tickets.value == nil)
        #expect(!form.isAdmitted && form.subject.isEmpty && form.body.isEmpty && !form.write.canRetryReviewed)
        attemptAllEdits(form)
        #expect(form.subject.isEmpty && form.body.isEmpty && form.kind == .bug && form.severity == .normal)
        let before = await server.requests
        await form.write.retryReviewed()
        #expect(await !form.save())
        #expect(model.formForNewTicket() == nil)
        #expect(await server.requests == before)
    }
}
