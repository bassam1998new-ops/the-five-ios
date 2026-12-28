import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

private struct FakeMedia: ProofConverting {
    var result: Result<Data, ProofFault>

    func jpeg(at _: URL) async -> Result<Data, ProofFault> {
        result
    }

    func mp4(at _: URL) async -> Result<Data, ProofFault> {
        result
    }
}

@Suite("Making proof fit")
@MainActor
struct ProofMediaTests {
    @Test func aPhotoIsKeptAsLargeAsFits() throws {
        var tried: [Int] = []
        let result = ProofPlan.photo(longestSide: 8000) { side, _ in
            tried.append(side)
            return Data(count: side > 3000 ? ProofLimits.photoBytes + 1 : 10)
        }
        #expect(try result.get().count == 10)
        #expect(tried == [4096, 4096, 4096, 3072, 3072, 3072, 2304])
        let small = ProofPlan.photo(longestSide: 100) { side, _ in Data(count: side) }
        #expect(try small.get().count == 100)
        let never = ProofPlan.photo(longestSide: 600) { _, _ in Data(count: ProofLimits.photoBytes + 1) }
        #expect(never == .failure(.photoTooLarge))
    }

    @Test func aVideoMustLastOneToThirtySecondsAndFit() async throws {
        let fits: @Sendable (Int) async -> Data? = { step in Data(count: step < 2 ? ProofLimits.videoBytes + 1 : 5) }
        #expect(await ProofPlan.video(seconds: 0.4, export: fits) == .failure(.videoTooShort))
        #expect(await ProofPlan.video(seconds: 31, export: fits) == .failure(.videoTooLong))
        #expect(try await ProofPlan.video(seconds: 30.1, export: fits).get().count == 5)
        let large = await ProofPlan.video(seconds: 3) { _ in Data(count: ProofLimits.videoBytes + 1) }
        #expect(large == .failure(.videoTooLarge))
    }

    @Test func aChosenFileIsSentOnlyWhenItCanBeMadeToFit() async throws {
        let page = try await EmployeePage(.employee, including: [.correctionProof])
        let file = URL(fileURLWithPath: "/sample.heic")
        let refused = try MyAttendanceModel(context: page.context, media: FakeMedia(result: .failure(.unreadable)))
        await refused.loadCorrections()
        let id = try #require(refused.corrections.value?.first { $0.evidence != nil }?.id)
        await refused.proof(for: id).choose(file, for: .photo)
        #expect(refused.proof(for: id).phase == .rejected("proof.unreadable"))
        #expect(await page.server.requests.allSatisfy { !$0.hasSuffix("/evidence") })

        let taken = try MyAttendanceModel(context: page.context, media: FakeMedia(result: .success(Data([1]))))
        await taken.loadCorrections()
        await taken.proof(for: id).choose(file, for: .photo)
        #expect(taken.corrections.value?.first { $0.id == id }?.evidence?.received == [.photo])
    }
}
