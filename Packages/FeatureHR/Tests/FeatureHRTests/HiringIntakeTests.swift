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

    private struct AttachedCV {
        let model: CandidatesModel
        let cv: CandidateCVModel
        let server: PreviewServer
    }

    private func attachedCV() async throws -> AttachedCV {
        let (model, server) = try await setup()
        let id = try #require(model.rows.first).id
        await model.open(id)
        let cv = model.cvModel(for: id)
        await cv.activate()
        cv.choose(DocumentFile(name: "sample.pdf", contentType: "application/pdf", data: Data("%PDF-1.4".utf8)))
        await cv.upload()
        try #require(cv.canOpen)
        return AttachedCV(model: model, cv: cv, server: server)
    }

    @Test(arguments: [false, true])
    func aRightsRefreshWithdrawsHeldStorageBeforeAnyPrivatePublication(stillAllowed: Bool) async throws {
        let fixture = try await attachedCV()
        let cv = fixture.cv
        let server = fixture.server
        let hold = PreviewResponseHold()
        await server.failNext("_cv.pdf", .held(hold))
        let older = Task { await cv.open() }
        defer {
            older.cancel()
            Task { await hold.release() }
            cv.retire()
        }
        try #require(await hold.waitForArrival())
        #expect(cv.isBusy && cv.previewURL == nil)
        let olderFolder = try #require(cv.pendingPreviewFolder)
        if !stillAllowed { await server.setReach("candidates", "team", for: .owner) }
        await cv.load()
        #expect(fixture.model.detail.value?.candidate.id == cv.candidate)
        #expect(cv.canOpen == stillAllowed && !cv.isBusy && cv.previewURL == nil)
        let path = olderFolder.appendingPathComponent("CV.pdf")
        #expect(!FileManager.default.fileExists(atPath: path.path))
        if stillAllowed {
            await cv.open()
            let newer = try #require(cv.previewURL)
            let bytes = try Data(contentsOf: newer)
            #expect(newer.lastPathComponent == path.lastPathComponent && newer != path)
            await hold.release()
            await older.value
            #expect(cv.previewURL == newer && cv.problem == nil)
            #expect(try Data(contentsOf: newer) == bytes)
            #expect(!FileManager.default.fileExists(atPath: olderFolder.path))
        } else {
            #expect(cv.rights.value?.canOpen == false)
            let requests = await server.requests
            await cv.open()
            #expect(await server.requests == requests)
            await hold.release()
            await older.value
            #expect(cv.previewURL == nil && cv.problem == nil && !cv.canOpen)
            #expect(!FileManager.default.fileExists(atPath: path.path))
            #expect(!FileManager.default.fileExists(atPath: olderFolder.path))
        }
    }

    @Test func aHeldLinkCannotReachStorageAfterRightsAreWithdrawn() async throws {
        let fixture = try await attachedCV()
        let cv = fixture.cv
        let server = fixture.server
        let hold = PreviewResponseHold()
        let route = "/hiring/candidates/\(cv.candidate.uuidString.lowercased())/cv/open"
        await server.failNext(route, .held(hold))
        let older = Task { await cv.open() }
        defer {
            older.cancel()
            Task { await hold.release() }
            cv.retire()
        }
        try #require(await hold.waitForArrival())
        let folder = try #require(cv.pendingPreviewFolder)
        await server.setReach("candidates", "team", for: .owner)
        await cv.load()
        let requests = await server.requests
        await hold.release()
        await older.value
        #expect(await server.requests == requests)
        #expect(fixture.model.detail.value?.candidate.id == cv.candidate)
        #expect(cv.rights.value?.canOpen == false && !cv.canOpen)
        #expect(cv.previewURL == nil && cv.problem == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func anOlderAllowedRightsReadCannotReplaceTheNewestDeniedRead() async throws {
        let fixture = try await attachedCV()
        let cv = fixture.cv
        let server = fixture.server
        let hold = PreviewResponseHold()
        let route = "/hiring/candidates/\(cv.candidate.uuidString.lowercased())/cv"
        await server.failNext(route, .held(hold))
        let older = Task { await cv.load() }
        defer {
            older.cancel()
            Task { await hold.release() }
            cv.retire()
        }
        try #require(await hold.waitForArrival())
        #expect(!cv.canOpen && cv.previewURL == nil)
        await server.setReach("candidates", "team", for: .owner)
        await cv.load()
        #expect(fixture.model.detail.value?.candidate.id == cv.candidate)
        #expect(cv.rights.value?.canOpen == false && !cv.canOpen)
        await hold.release()
        await older.value
        #expect(cv.rights.value?.canOpen == false && !cv.canOpen)
        #expect(cv.previewURL == nil && cv.problem == nil)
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

extension HiringIntakeTests {
    @Test(arguments: [false, true])
    func aSameCandidateParentReadWithdrawsHeldPreviewAndReadmitsOnlyVerifiedRights(fresh: Bool) async throws {
        let fixture = try await attachedCV()
        let cv = fixture.cv
        let server = fixture.server
        let hold = PreviewResponseHold()
        await server.failNext("_cv.pdf", .held(hold))
        let older = Task { await cv.open() }
        defer {
            older.cancel()
            Task { await hold.release() }
            cv.retire()
        }
        try #require(await hold.waitForArrival())
        let olderFolder = try #require(cv.pendingPreviewFolder)
        let path = "/v1/hiring/candidates/\(cv.candidate.uuidString.lowercased())"
        let expectedReads = ["GET " + path, "GET " + path + "/cv"]
        await server.setReach("candidates", "team", for: .owner)
        let before = await server.requests
        let parentHold = PreviewResponseHold()
        await server.failNext(path, .held(parentHold))
        let refreshing = Task { await fixture.model.open(cv.candidate, fresh: fresh) }
        defer {
            refreshing.cancel()
            Task { await parentHold.release() }
        }
        try #require(await parentHold.waitForArrival())
        #expect(!cv.canOpen && cv.pendingPreviewFolder == nil && !cv.needsRightsRefresh)
        let waiting = await server.requests
        await cv.activate()
        #expect(await server.requests == waiting)
        await parentHold.release()
        await refreshing.value
        let denied = await server.requests
        #expect(Array(denied.dropFirst(before.count)) == expectedReads)
        #expect(fixture.model.detail.value?.candidate.id == cv.candidate)
        #expect(cv.rights.value?.canOpen == false && !cv.isBusy && !cv.canOpen && cv.previewURL == nil)
        await server.setReach("candidates", "all", for: .owner)
        await fixture.model.open(cv.candidate, fresh: fresh)
        let readmitted = await server.requests
        #expect(Array(readmitted.dropFirst(denied.count)) == expectedReads)
        #expect(cv.canOpen && cv.previewURL == nil)
        await cv.activateIfNeeded()
        #expect(await server.requests == readmitted)
        await cv.open()
        let newer = try #require(cv.previewURL)
        await hold.release()
        await older.value
        #expect(cv.previewURL == newer && cv.problem == nil)
        #expect(FileManager.default.fileExists(atPath: newer.path))
        #expect(!FileManager.default.fileExists(atPath: olderFolder.path))
    }

    @Test func changingTheSelectedCandidateCannotReviveTheEarlierPreview() async throws {
        let fixture = try await attachedCV()
        let cv = fixture.cv
        let server = fixture.server
        let other = try #require(fixture.model.rows.first { $0.id != cv.candidate })
        let hold = PreviewResponseHold()
        await server.failNext("_cv.pdf", .held(hold))
        let older = Task { await cv.open() }
        defer {
            older.cancel()
            Task { await hold.release() }
            cv.retire()
        }
        try #require(await hold.waitForArrival())
        await fixture.model.open(other.id)
        #expect(!cv.canOpen && cv.previewURL == nil && !cv.isBusy)
        let before = await server.requests
        await fixture.model.open(cv.candidate)
        let after = await server.requests
        let path = "/v1/hiring/candidates/\(cv.candidate.uuidString.lowercased())"
        #expect(Array(after.dropFirst(before.count)) == ["GET " + path, "GET " + path + "/cv"])
        #expect(cv.canOpen && cv.previewURL == nil)
        await cv.activateIfNeeded()
        #expect(await server.requests == after)
        await cv.open()
        let newer = try #require(cv.previewURL)
        await hold.release()
        await older.value
        #expect(cv.previewURL == newer && cv.problem == nil)
        #expect(FileManager.default.fileExists(atPath: newer.path))
    }
}
