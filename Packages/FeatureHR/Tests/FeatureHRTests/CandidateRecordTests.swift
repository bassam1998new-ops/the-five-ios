import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("A candidate's record")
struct CandidateRecordTests {
    private struct Opened {
        let candidates: CandidatesModel
        let record: CandidateRecordModel
        let server: PreviewServer
    }

    private func opened() async throws -> Opened {
        let server = PreviewServer(enabling: ["hiring"])
        let signedIn = try await SignedIn(.owner, server: server)
        let candidates = try await CandidatesModel(context: signedIn.context())
        await candidates.reload()
        let id = try #require(candidates.list.value?.candidates.first).id
        await candidates.open(id)
        let record = CandidateRecordModel(candidates: candidates, candidate: id)
        await record.load()
        return Opened(candidates: candidates, record: record, server: server)
    }

    @Test func aNoteIsSavedOnceAndListedFirst() async throws {
        let opened = try await opened()
        let record = opened.record
        #expect(record.draft == nil)
        record.text = "  Strong on detail.  "
        record.audience = .onlyMe
        await opened.server.failNext("/notes", .answerLost)
        await record.sendNote()
        #expect(record.note.unconfirmedDraft != nil)
        await record.sendNote()
        #expect(record.note.isSaved)
        #expect(record.text.isEmpty)
        let notes = try #require(record.notes.value)
        #expect(notes.filter { $0.text == "Strong on detail." }.count == 1)
        #expect(notes.first?.audience == .onlyMe)
    }

    @Test func addingToARoleShowsTheApplication() async throws {
        let opened = try await opened()
        let role = try #require(opened.record.openRoles.first)
        await opened.record.add(to: role.id)
        #expect(opened.record.addition.isSaved)
        #expect(opened.candidates.detail.value?.applications.contains { $0.roleID == role.id } == true)
        #expect(!opened.record.openRoles.contains { $0.id == role.id })
    }

    @Test func everyHiringKeyHasEnglishAndArabic() {
        let english = FiveFeatureLocalization.keys(language: .english, table: "Hiring")
        #expect(!english.isEmpty)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: "Hiring"))
    }
}
