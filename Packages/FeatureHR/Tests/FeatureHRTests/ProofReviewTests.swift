import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("Opening the proof of a correction", .serialized)
@MainActor
struct ProofReviewTests {
    /// The sample correction with proof already sent, and one without.
    private let answered = "3c4d5e6f-0000-4000-8000-000000000000"
    private let silent = "1a2b3c4d-0000-4000-8000-000000000000"

    private struct Opened {
        let server: PreviewServer
        let model: ProofReviewModel
    }

    private func open(
        _ correction: String, features: Set<HRServerFeature> = [.correctionProof]
    ) async throws -> Opened {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let model = try ProofReviewModel(
            correction: #require(UUID(uuidString: correction)), api: me.api, scope: me.scope, report: { _ in }
        )
        await model.load()
        return Opened(server: me.server, model: model)
    }

    @Test func aPhotoStaysInMemory() async throws {
        let model = try await open(answered).model
        let file = try #require(model.files.value?.first)
        await model.open(file)
        guard case let .photo(data) = model.shown?.content else {
            Issue.record("Expected a photo")
            return
        }
        #expect(!data.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: ProofVideoCopy.folder.path))
        model.close()
        #expect(model.shown == nil)
    }

    @Test func nothingSentIsSaidPlainly() async throws {
        #expect(try await open(silent).model.isMissing)
    }

    @Test func aFileThatIsGoneIsSaidPlainly() async throws {
        let page = try await open(answered)
        let file = try #require(page.model.files.value?.first)
        await page.server.failNext("/evidence/", .refused(status: 404, code: "not_found"))
        await page.model.open(file)
        #expect(page.model.shown == nil)
        #expect(page.model.isMissing)
    }

    @Test func theServerOffersNothingWhileItIsOff() async throws {
        #expect(try await open(answered, features: []).model.files.problem?.kind == .notAvailable)
    }
}
