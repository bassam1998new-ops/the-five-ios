import CoreContracts
import CoreNetwork
import Foundation
import Testing

@Suite("HR questions and the employee's answers on the wire")
struct QuestionsAPITests {
    @Test func theQuestionAndTheReplyReachBothSides() async throws {
        let owner = try await SignedIn(.owner)
        let me = try await SignedIn(.employee, server: owner.server)
        let mine = try await me.api.leaveRequests(me.scope, of: .me).get()
        let asked = try #require(mine.first { $0.status == .moreInfo })
        #expect(asked.messages.map(\.kind) == [.question])

        _ = try await me.api.replyAboutLeave(me.scope, key: UUID(), id: asked.id, message: "Yes").get()
        let after = try await me.api.leaveRequests(me.scope, of: .me).get()
        let answered = try #require(after.first { $0.id == asked.id })
        #expect(answered.status == .pending)
        #expect(answered.messages.map(\.text).last == "Yes")
        let again = await me.api.replyAboutLeave(me.scope, key: UUID(), id: asked.id, message: "Again")
        #expect(again.failure?.kind == .conflict)
    }

    @Test func aFileAndALocationAnswerACorrection() async throws {
        let me = try await SignedIn(.employee)
        let row = try #require(try await me.api.myCorrections(me.scope).get().first { $0.evidence != nil })
        #expect(row.evidence?.missing == [.photo, .location])

        let photo = DocumentFile(name: "a.jpg", contentType: "image/jpeg", data: Data([1, 2, 3]))
        let evidence = try await me.api.uploadEvidence(me.scope, correction: row.id, proof: .photo, photo).get()
        _ = try await me.api.finishEvidence(me.scope, correction: row.id, evidence: evidence).get()
        _ = try await me.api.finishEvidence(me.scope, correction: row.id, evidence: evidence).get()
        let fix = DeviceFix(latitude: 0, longitude: 0, accuracyMeters: 10, takenAt: Date())
        let key = UUID()
        _ = try await me.api.sendCorrectionLocation(me.scope, key: key, id: row.id, fix: fix).get()
        _ = try await me.api.sendCorrectionLocation(me.scope, key: key, id: row.id, fix: fix).get()

        let done = try #require(try await me.api.myCorrections(me.scope).get().first { $0.id == row.id })
        #expect(done.evidence?.status == .answered)
        #expect(done.evidence?.received == [.photo, .location])
        #expect(done.question == nil)
    }
}
