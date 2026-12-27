import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Offer status and chronology on the selected application")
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
            ], space: .management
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
        await setup.signedIn.server.requests.filter { $0.hasSuffix("/offer-timeline") }.count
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
        #expect(record.response.offer?.sentAt == nil && record.response.offer?.candidateSignedAt == nil)
        #expect(record.response.offer?.expiresAt == nil)
        let candidate = setup.candidate.id.uuidString.lowercased()
        let application = setup.application.id.uuidString.lowercased()
        let requests = await setup.signedIn.server.requests
        let role = setup.application.roleID.uuidString.lowercased()
        #expect(Array(requests.dropFirst(before)) == [
            "GET /v1/hiring/candidates/\(candidate)",
            "GET /v1/hiring/applications/\(application)/offer-timeline",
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
        await setup.signedIn.server.failNext("/offer-timeline", .offline)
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

    @Test func aSignedTimelineKeepsTheActualRecordedInstantsAndRetiresOnSharedAccessLoss() async throws {
        let setup = try await setup(candidate: 2)
        let model = model(setup)
        await model.load()
        guard case let .current(record) = model.phase else { Issue.record("Expected recorded offer"); return }
        let offer = try #require(record.response.offer)
        #expect(offer.status == .signed)
        let sentAt = try #require(ServerDate.instant("2026-12-20T08:00:00Z"))
        let signedAt = try #require(ServerDate.instant("2026-12-21T11:00:00Z"))
        let expiresAt = try #require(ServerDate.instant("2026-12-31T23:00:00Z"))
        #expect(offer.sentAt == sentAt)
        #expect(offer.candidateSignedAt == signedAt)
        #expect(offer.expiresAt == expiresAt)
        await setup.parent.tell(APIProblem(.denied))
        #expect(model.phase == .failed(APIProblem(.denied)))
        #expect(setup.parent.activeOffer == nil)
    }

    @Test func aLateTimelineCannotReturnAfterParentAccessLossOrNavigation() async throws {
        for revoke in [true, false] {
            let setup = try await setup(candidate: 2)
            let gate = OfferTimelineGate()
            let model = ApplicationOfferModel(
                parent: setup.parent, candidateID: setup.candidate.id,
                roleID: setup.application.roleID, applicationID: setup.application.id
            ) { id in
                let result = await setup.signedIn.api.applicationOfferTimeline(setup.signedIn.scope, application: id)
                await gate.hold()
                return result
            }
            let load = Task { await model.load() }
            defer { gate.finish(); load.cancel() }
            try #require(await gate.waitForArrival())
            if revoke { await setup.parent.tell(APIProblem(.denied)) } else { model.retire() }
            let cleared = model.phase
            gate.finish()
            await load.value
            #expect(cleared == (revoke ? .failed(APIProblem(.denied)) : .idle))
            #expect(model.phase == cleared)
            #expect(setup.parent.activeOffer == nil)
        }
    }

    @Test func revokedParentNeverReopensTheOldOfferRoute() async throws {
        let setup = try await setup()
        let offer = model(setup)
        await offer.load()
        await setup.parent.tell(APIProblem(.denied))
        let before = await offerReadCount(setup)
        await offer.load()
        #expect(offer.phase == .failed(APIProblem(.denied)))
        #expect(await offerReadCount(setup) == before)
    }

    @Test func openingAnotherApplicationRetiresThePreviousRecord() async throws {
        let setup = try await setup()
        let first = model(setup)
        await first.load()
        guard case .current = first.phase else { Issue.record("Expected current offer"); return }
        let candidate = try #require(setup.parent.rows.dropFirst().first)
        let detail = try await setup.signedIn.api.hiringCandidate(setup.signedIn.scope, id: candidate.id).get()
        let application = try #require(detail.applications.first)
        let second = ApplicationOfferModel(
            parent: setup.parent, candidateID: candidate.id,
            roleID: application.roleID, applicationID: application.id
        )
        await second.load()
        #expect(first.phase == .idle)
        guard case let .current(record) = second.phase else { Issue.record("Expected selected offer"); return }
        #expect(record.response.applicationID == application.id && record.response.offer == nil)
        first.retire()
        #expect(second.phase == .current(record))
        #expect(setup.parent.activeOffer === second)
        let before = await offerReadCount(setup)
        await first.load()
        #expect(await offerReadCount(setup) == before)
        #expect(second.phase == .current(record) && setup.parent.activeOffer === second)
    }
}

@MainActor
private final class OfferTimelineGate {
    private var release: CheckedContinuation<Void, Never>?
    private var finished = false

    func hold() async {
        guard !finished, !Task.isCancelled else { return }
        await withCheckedContinuation { release = $0 }
    }

    func waitForArrival() async -> Bool {
        for _ in 0 ..< 400 {
            if release != nil { return true }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return false }
        }
        return false
    }

    func finish() {
        finished = true
        release?.resume()
        release = nil
    }
}
