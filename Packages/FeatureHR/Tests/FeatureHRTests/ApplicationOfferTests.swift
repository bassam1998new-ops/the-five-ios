import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Offer status on the selected application")
struct ApplicationOfferTests {
    private struct Setup {
        let signedIn: SignedIn
        let parent: CandidatesModel
        let candidate: HiringCandidate
        let application: HiringApplication
    }

    private func setup(candidate index: Int = 0) async throws -> Setup {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: ["hiring"]))
        let context = try await signedIn.context(
            features: [.hiring], destinations: [
                .management(.candidates),
                .management(.hiringPipeline),
                .management(.roles),
            ]
        )
        let parent = CandidatesModel(context: context)
        await parent.reload()
        let candidate = try #require(parent.rows.dropFirst(index).first)
        let detail = try await signedIn.api.hiringCandidate(signedIn.scope, id: candidate.id).get()
        let application = try #require(detail.applications.first)
        return Setup(signedIn: signedIn, parent: parent, candidate: candidate, application: application)
    }

    private func model(_ setup: Setup, roleID: UUID? = nil, applicationID: UUID? = nil) -> ApplicationOfferModel {
        ApplicationOfferModel(
            parent: setup.parent, candidateID: setup.candidate.id,
            roleID: roleID ?? setup.application.roleID, applicationID: applicationID ?? setup.application.id
        )
    }

    private func offerReadCount(_ setup: Setup) async -> Int {
        await setup.signedIn.server.requests.filter { $0.hasSuffix("/offer-status") }.count
    }

    @Test func aCurrentReadNamesOnlyTheSelectedApplicationAndNeverWrites() async throws {
        let setup = try await setup()
        let model = model(setup)
        let before = await setup.signedIn.server.requests.count
        let beforeWrites = await setup.signedIn.server.writeKeys.count
        await model.load()
        guard case let .current(record) = model.phase else { Issue.record("Expected current offer"); return }
        #expect(record.response.applicationID == setup.application.id)
        #expect(record.candidateName == setup.candidate.name)
        #expect(record.roleTitle == setup.parent.roleTitle(setup.application.roleID))
        #expect(record.response.offer?.status == .draft)
        let candidate = setup.candidate.id.uuidString.lowercased()
        let application = setup.application.id.uuidString.lowercased()
        let requests = await setup.signedIn.server.requests
        let role = setup.application.roleID.uuidString.lowercased()
        #expect(Array(requests.dropFirst(before)) == [
            "GET /v1/hiring/candidates/\(candidate)",
            "GET /v1/hiring/applications/\(application)/offer-status",
            "GET /v1/hiring/roles/\(role)",
            "GET /v1/hiring/candidates/\(candidate)",
        ])
        #expect(await setup.signedIn.server.writeKeys.count == beforeWrites)
        model.retire()
        #expect(model.phase == .idle)
    }

    @Test func knownAbsenceIsDifferentFromARefusal() async throws {
        let setup = try await setup(candidate: 1)
        let model = model(setup)
        await model.load()
        guard case let .current(record) = model.phase else { Issue.record("Expected explicit null"); return }
        #expect(record.response.offer == nil)
        await setup.signedIn.server.setReach("pipeline", "none", for: .owner)
        await model.load()
        #expect(model.phase == .failed(APIProblem(.denied)))
        #expect(setup.parent.list.value != nil, "Offer-only refusal does not discard authorized candidates")
    }

    @Test func anApplicationFromAnotherRoleOrCandidateNeverReachesTheOfferRead() async throws {
        let setup = try await setup()
        let wrongRole = model(setup, roleID: UUID())
        let anotherApplication = model(setup, applicationID: UUID())
        let before = await offerReadCount(setup)
        for model in [wrongRole, anotherApplication] {
            await model.load()
            #expect(model.phase == .failed(APIProblem(.notFound)))
        }
        #expect(await offerReadCount(setup) == before)
    }

    @Test func aDeniedRoleTitleDoesNotExposeTheOldNameOrInventAnOfferDenial() async throws {
        let setup = try await setup()
        let model = model(setup)
        let role = setup.application.roleID.uuidString.lowercased()
        await setup.signedIn.server.failNext("/v1/hiring/roles/" + role, .refused(status: 403, code: "forbidden"))
        await model.load()
        guard case let .current(record) = model.phase else { Issue.record("Offer read remains authorized"); return }
        #expect(record.roleTitle == nil)
        #expect(record.response.applicationID == setup.application.id)
    }

    @Test func refreshFailureDoesNotDisplayThePreviousOfferOrAbsence() async throws {
        let setup = try await setup()
        let model = model(setup)
        await model.load()
        guard case .current = model.phase else { Issue.record("Expected current offer"); return }
        await setup.signedIn.server.failNext("/offer-status", .offline)
        await model.load()
        #expect(model.phase == .failed(APIProblem(.unreachable)))
        await model.load()
        guard case .current = model.phase else { Issue.record("Retry should restore verified data"); return }
    }

    @Test func losingTheCandidateAfterTheOfferReadClearsEverything() async throws {
        let setup = try await setup()
        let model = model(setup)
        await model.load()
        let path = "/v1/hiring/candidates/" + setup.candidate.id.uuidString.lowercased()
        await setup.signedIn.server.failNext(path, .refused(status: 403, code: "forbidden"), skipping: 1)
        await model.load()
        #expect(model.phase == .failed(APIProblem(.denied)))
        #expect(setup.parent.list.value == nil)
    }

    @Test func sessionEndsOrNavigationRetiresOnlyTheCurrentRecord() async throws {
        let setup = try await setup()
        let model = model(setup)
        await model.load()
        model.retire()
        #expect(model.phase == .idle)
        await model.load()
        guard case .current = model.phase else { Issue.record("Expected current record again"); return }
        _ = await setup.signedIn.session.signOut()
        await model.load()
        #expect(model.phase == .failed(APIProblem(.signedOut)))
    }
}
