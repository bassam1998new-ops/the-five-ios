import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

@Suite("Hiring intake adapter")
struct HiringIntakeAPITests {
    private func signedIn(_ person: PreviewPerson = .owner) async throws -> SignedIn {
        try await SignedIn(person, server: PreviewServer(enabling: ["hiring", "uploads"]))
    }

    @Test func createUsesCurrentActionAuthorityAndOneRetryKey() async throws {
        let setup = try await signedIn()
        #expect(try await setup.api.canAddHiringCandidate(setup.scope).get())
        let key = UUID()
        let draft = CandidateIntake(name: "Synthetic New Candidate")
        await setup.server.failNext("/hiring/candidates", .answerLost)
        let first = await setup.api.createCandidate(setup.scope, key: key, draft)
        #expect(throws: APIProblem.self) { try first.get() }
        let saved = try await setup.api.createCandidate(setup.scope, key: key, draft).get()
        #expect(saved.application == .notRequested)
        let list = try await setup.api.hiringCandidates(setup.scope).get()
        #expect(list.candidates.filter { $0.name == draft.name }.map(\.id) == [saved.candidateID])
        #expect(await setup.server.writeKeys == [key.uuidString.lowercased(), key.uuidString.lowercased()])
        let lead = try await signedIn(.lead)
        let canAdd = try await lead.api.canAddHiringCandidate(lead.scope).get()
        #expect(!canAdd)
        let denied = await lead.api.createCandidate(lead.scope, key: UUID(), draft)
        #expect(throws: APIProblem.self) { try denied.get() }
    }

    @Test func partialRoleFailureDoesNotLoseTheCandidateReceipt() async throws {
        let setup = try await signedIn()
        var draft = CandidateIntake(name: "Synthetic Candidate with Unknown Role")
        draft.roleID = UUID()
        let receipt = try await setup.api.createCandidate(setup.scope, key: UUID(), draft).get()
        #expect(receipt.application == .failed)
        let record = try await setup.api.hiringCandidate(setup.scope, id: receipt.candidateID).get()
        #expect(record.candidate.name == draft.name && record.applications.isEmpty)
    }

    @Test func attachAndOpenOnlyUseTheSelectedCandidate() async throws {
        let setup = try await signedIn()
        let rows = try await setup.api.hiringCandidates(setup.scope).get().candidates
        let first = try #require(rows.first).id
        let second = try #require(rows.dropFirst().first).id
        let rights = try await setup.api.candidateCVRights(setup.scope, id: first).get()
        #expect(rights == CandidateCVRights(canUpload: true, canOpen: false))
        let file = DocumentFile(name: "sample.pdf", contentType: "application/pdf", data: Data("%PDF-1.4".utf8))
        let registration = try await setup.api.uploadCandidateCV(setup.scope, id: first, file).get()
        let wrong = CandidateCVRegistration(candidateID: second, storagePath: registration.storagePath)
        let refused = await setup.api.attachCandidateCV(setup.scope, key: UUID(), wrong)
        #expect(throws: APIProblem.self) { try refused.get() }
        let key = UUID()
        let saved = try await setup.api.attachCandidateCV(setup.scope, key: key, registration).get()
        #expect(saved == first)
        #expect(try await setup.api.attachCandidateCV(setup.scope, key: key, registration).get() == first)
        #expect(try await setup.api.candidateCVRights(setup.scope, id: first).get().canOpen)
        let secondRights = try await setup.api.candidateCVRights(setup.scope, id: second).get()
        #expect(!secondRights.canOpen)
        let link = try await setup.api.candidateCVLink(setup.scope, id: first).get()
        #expect(link.filename == "CV.pdf")
        let data = try await setup.api.candidateCVData(setup.scope, link).get()
        #expect(!data.isEmpty)
    }

    @Test func badFilesAreNeverSent() async throws {
        let setup = try await signedIn()
        let id = UUID()
        let bad = DocumentFile(name: "sample.png", contentType: "image/png", data: Data([1]))
        let large = DocumentFile(
            name: "sample.pdf", contentType: "application/pdf", data: Data(count: CandidateCVKind.limit + 1)
        )
        for file in [bad, large] {
            let failure = await setup.api.uploadCandidateCV(setup.scope, id: id, file)
            #expect(throws: APIProblem(.invalid)) { try failure.get() }
        }
        #expect(await setup.server.requests.allSatisfy { !$0.hasSuffix("/uploads/sign") })
    }

    @Test func stageAlwaysSendsAnExplicitEmailChoice() async throws {
        let setup = try await signedIn()
        let candidates = try await setup.api.hiringCandidates(setup.scope).get().candidates
        let candidate = try #require(candidates.first)
        let record = try await setup.api.hiringCandidate(setup.scope, id: candidate.id).get()
        let app = try #require(record.applications.first)
        let change = HiringStageMove(
            candidateID: candidate.id, applicationID: app.id, from: app.stage, to: .offer, reason: nil
        )
        #expect(!change.notifyCandidate)
        // The synthetic server rejects a missing Boolean. It never sends mail.
        let result = try await setup.api.moveCandidate(setup.scope, change).get()
        #expect(result.applicationID == app.id && result.to == .offer)
    }
}
