import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Candidate intake and CV")
struct HiringIntakeTests {
    private func setup() async throws -> (CandidatesModel, PreviewServer) {
        let server = PreviewServer(enabling: ["hiring", "uploads"])
        let signedIn = try await SignedIn(.owner, server: server)
        let context = try await signedIn.context(features: [.hiring, .uploads])
        let model = CandidatesModel(context: context)
        await model.reload()
        return (model, server)
    }

    @Test func candidateIntakeRetriesPreciselyAndUsesTheReturnedID() async throws {
        let (model, server) = try await setup()
        #expect(model.mayAddCandidate)
        let form = CandidateIntakeModel(parent: model)
        form.name = "  Synthetic Intake  "
        await server.failNext("/hiring/candidates", .answerLost, skipping: 0)
        // The fault matches the POST, not the separate candidate-abilities GET.
        await form.submit()
        #expect(form.write.unconfirmedDraft != nil)
        #expect(form.canClose && form.isLocked)
        await form.submit()
        let receipt = try #require(form.receipt)
        #expect(form.write.isSaved && receipt.application == .notRequested)
        #expect(model.rows.filter { $0.name == "Synthetic Intake" }.map(\.id) == [receipt.candidateID])
        #expect(await server.requests.filter { $0 == "POST /v1/hiring/candidates" }.count == 2)
    }

    @Test func onlyASpecificNameConflictCanBeConfirmedAsDistinct() async throws {
        let (model, _) = try await setup()
        let form = CandidateIntakeModel(parent: model)
        form.name = "Existing Name"
        let draft = form.draft
        form.recordDuplicateConflict(APIProblem(.conflict), sent: draft)
        #expect(!form.canConfirmDistinct && !form.draft.distinct)
        form.recordDuplicateConflict(APIProblem(.conflict, fields: ["distinct": "confirm"]), sent: draft)
        #expect(form.canConfirmDistinct && !form.draft.distinct)
        form.confirmDistinct()
        #expect(form.draft.distinct)
        form.email = PreviewPerson.employee.email
        #expect(!form.draft.distinct)
    }

    @Test func aRevokedCreateIsNotSentAndNoFormDataRemains() async throws {
        let (model, server) = try await setup()
        let form = CandidateIntakeModel(parent: model)
        form.name = "Synthetic revoked"
        await server.setReach("candidates", "none", for: .owner)
        await form.submit()
        #expect(!model.mayAddCandidate && form.name.isEmpty && form.receipt == nil)
        #expect(await server.requests.allSatisfy { $0 != "POST /v1/hiring/candidates" })
    }

    @Test func cvCancellationDoesNotUploadAndALostAttachRetriesOneRegistration() async throws {
        let (model, server) = try await setup()
        let id = try #require(model.rows.first).id
        await model.open(id)
        let cv = model.cvModel(for: id)
        await cv.activate()
        #expect(cv.canUpload && !cv.canOpen)
        let file = DocumentFile(name: "sample.pdf", contentType: "application/pdf", data: Data("%PDF-1.4".utf8))
        cv.choose(file)
        cv.cancelSelection()
        #expect(cv.file == nil)
        #expect(await server.requests.allSatisfy { !$0.hasSuffix("/uploads/sign") })
        cv.choose(file)
        let path = "/hiring/candidates/\(id.uuidString.lowercased())/cv"
        await server.failNext(path, .answerLost, skipping: 2)
        await cv.upload()
        #expect(!cv.attached && cv.write.unconfirmedDraft != nil && !cv.canChoose)
        model.pauseCV(id)
        #expect(cv.file == nil && !cv.canUpload)
        let resumed = model.cvModel(for: id)
        #expect(resumed === cv)
        await resumed.activate()
        await resumed.upload()
        #expect(cv.attached && cv.checkedAfterAttach && cv.canOpen)
        #expect(await server.requests.filter { $0 == "POST /v1/uploads/sign" }.count == 1)
        #expect(await server.requests.filter { $0 == "POST /v1" + path }.count == 2)
        await cv.open()
        let preview = try #require(cv.previewURL)
        #expect(FileManager.default.fileExists(atPath: preview.path))
        cv.retire()
        #expect(cv.previewURL == nil && !FileManager.default.fileExists(atPath: preview.path))
        #expect(!cv.canOpen && !cv.canUpload)
    }

    @Test func aRevokedCVUploadIsNeverSentAndNoBytesRemain() async throws {
        let (model, server) = try await setup()
        let id = try #require(model.rows.first).id
        await model.open(id)
        let cv = CandidateCVModel(parent: model, candidate: id)
        await cv.activate()
        cv.choose(DocumentFile(name: "sample.pdf", contentType: "application/pdf", data: Data("%PDF".utf8)))
        await server.setReach("candidates", "none", for: .owner)
        await cv.upload()
        #expect(!cv.canUpload && cv.file == nil && !cv.attached)
        #expect(await server.requests.allSatisfy { !$0.hasSuffix("/uploads/sign") })
    }

    @Test func readAccessNeverAdmitsStageOrEmailWrites() async throws {
        let (model, server) = try await setup()
        let candidate = try #require(model.rows.first)
        await model.open(candidate.id)
        let application = try #require(model.detail.value?.applications.first)
        let move = HiringStageMove(
            candidateID: candidate.id, applicationID: application.id, from: application.stage, to: .offer,
            reason: nil, notifyCandidate: true, expectedEmail: candidate.email
        )
        await model.move(move)
        #expect(await server.requests.allSatisfy { !$0.hasSuffix("/stage") })
    }
}
