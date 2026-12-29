import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("Asking for more information, and answering")
@MainActor
struct QuestionsTests {
    @Test func aLostAnswerToAQuestionIsReadAndNotSentAgain() async throws {
        let session = try await ApprovalsSetup.open(.owner)
        let model = session.model
        let id = try #require(model.load.value?.first { $0.id.kind == .leave }?.id)
        await session.server.failNext("/v1/leave/requests/\(id.id.uuidString.lowercased())/question", .answerLost)

        await model.ask(id, note: "Who covers you?")
        let write = try #require(model.asks[id])
        #expect(write.unconfirmedDraft != nil)
        #expect(model.unconfirmed.map(\.id) == [id])
        await model.decide(id, .approve)
        #expect(model.writes[id] == nil)

        await write.retry()
        #expect(write.isSaved)
        await model.asked(id)
        #expect(model.notice == .asked(id))
        #expect(model.load.value?.contains { $0.id == id } == false)
        let sent = await session.server.requests
        #expect(sent.filter { $0.hasSuffix("/question") }.count == 1)
    }

    @Test func aCorrectionQuestionKeepsTheRowAndShowsWhatWasAsked() async throws {
        let session = try await ApprovalsSetup.open(.owner)
        let model = session.model
        let id = try #require(model.load.value?.first { $0.id.kind == .attendance }?.id)

        await model.ask(id, note: "too short", proof: [.photo])
        await model.ask(id, note: "Send a photo of the door, please.", proof: [])
        #expect(model.asks.isEmpty)
        await model.ask(id, note: "Send a photo of the door, please.", proof: [.photo])

        guard case let .correction(row) = model.item(id) else {
            Issue.record("The correction left the inbox")
            return
        }
        #expect(row.evidence?.proof == [.photo])
        #expect(row.evidence?.status == .open)
    }

    @Test func theEmployeeRepliesOnceEvenWhenTheAnswerIsLost() async throws {
        let session = try await EmployeePage(.employee)
        let model = try LeaveModel(context: session.context)
        await model.load()
        let id = try #require(model.allRequests.first { $0.status == .moreInfo }?.id)
        let path = "/v1/leave/requests/\(id.uuidString.lowercased())/reply"
        await session.server.failNext(path, .answerLost)

        await model.reply(to: id, "Yes, a family visit.")
        #expect(model.replyWrite(for: id).unconfirmedDraft != nil)
        await model.replyWrite(for: id).retry()
        await model.replyConfirmed(id)

        #expect(model.request(id)?.status == .pending)
        #expect(model.request(id)?.messages.last?.text == "Yes, a family visit.")
        let sent = await session.server.requests
        #expect(sent.filter { $0.hasSuffix("/reply") }.count == 1)
    }

    @Test func aLostHandOverOfAFileIsReadFirst() async throws {
        let session = try await EmployeePage(.employee, including: [.correctionProof])
        let model = try MyAttendanceModel(context: session.context)
        await model.loadCorrections()
        let id = try #require(model.corrections.value?.first { $0.evidence != nil }?.id)
        let proof = model.proof(for: id)
        let file = DocumentFile(name: "door.png", contentType: "image/png", data: Data([1]))
        await session.server.failNext("/finish", .answerLost)

        let ticket = try #require(proof.beginSelection(.photo, source: .files))
        try #require(proof.claim(ticket))
        await proof.sendPrepared(file, for: ticket)
        guard case .unconfirmed = proof.phase else {
            Issue.record("Expected an unsettled send, got \(proof.phase)")
            return
        }
        #expect(proof.isBlocked)
        await proof.check()

        #expect(proof.phase == .idle)
        #expect(model.corrections.value?.first { $0.id == id }?.evidence?.received == [.photo])
        let sent = await session.server.requests
        #expect(sent.filter { $0.hasSuffix("/finish") }.count == 1)
    }
}
