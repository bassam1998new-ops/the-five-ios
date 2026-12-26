import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Role candidate comparison")
struct RoleCandidateComparisonTests {
    private struct Setup {
        let signedIn: SignedIn
        let context: HRFeatureContext
        let role: UUID
        let first: UUID
        let second: UUID
        let unrelated: UUID
    }

    private func setup() async throws -> Setup {
        let server = PreviewServer(enabling: ["hiring"])
        let signedIn = try await SignedIn(.owner, server: server)
        let api = signedIn.api
        let scope = signedIn.scope
        let roles = try await api.hiringRoles(scope, status: .open).get().roles
        let role = try #require(roles.first).id
        let inRole = try await api.hiringCandidates(scope, roleID: role).get().candidates
        let first = try #require(inRole.first).id
        let all = try await api.hiringCandidates(scope).get().candidates
        let other = all.filter { candidate in !inRole.contains { $0.id == candidate.id } }
        let second = try #require(other.first).id
        let unrelated = try #require(other.dropFirst().first).id
        // In-process data only: the real app never creates links for comparison.
        _ = try await api.addCandidateToRole(
            scope, key: UUID(), CandidateRoleAddition(candidateID: second, roleID: role)
        ).get()
        let context = try await signedIn.context(
            features: [.hiring], destinations: [.management(.roles), .management(.candidates)]
        )
        return Setup(
            signedIn: signedIn,
            context: context,
            role: role,
            first: first,
            second: second,
            unrelated: unrelated
        )
    }

    @Test func onlyTwoVisibleRoleCandidatesCanBeSelected() async throws {
        let setup = try await setup()
        let review = RoleCandidateReviewModel(context: setup.context, roleID: setup.role)
        await review.reload()
        #expect(review.hasCurrentRead && !review.canCompare)
        #expect(Set(review.pages.load.value?.rows.map(\.id) ?? []) == [setup.first, setup.second])
        review.toggle(setup.unrelated)
        #expect(review.selected.isEmpty)
        review.toggle(setup.second)
        #expect(review.selected == [setup.second] && !review.canCompare)
        review.toggle(setup.first)
        #expect(review.selected == [setup.second, setup.first] && review.canCompare)
        review.toggle(setup.second)
        #expect(review.selected == [setup.first] && !review.canCompare)
        review.clearSelection()
        #expect(review.selected.isEmpty)
    }

    @Test func exactRoleApplicationsAreReReadAndNoNewWriteIsSent() async throws {
        let setup = try await setup()
        let before = await setup.signedIn.server.writeKeys.count
        let compare = RoleCandidateComparisonModel(
            context: setup.context, roleID: setup.role, candidateIDs: [setup.first, setup.second]
        )
        await compare.load()
        let current = try #require(compare.snapshot.value)
        #expect(current.roleID == setup.role)
        #expect(current.first.id == setup.first && current.second.id == setup.second)
        #expect(current.first.match != nil && current.second.match == nil)
        #expect(current.differs(.match))
        #expect(!current.differs(.notice))
        #expect(current.fields(differencesOnly: true).contains(.match))
        #expect(!current.fields(differencesOnly: true).contains(.notice))
        #expect(await setup.signedIn.server.writeKeys.count == before)
        await compare.retire()
        #expect(compare.snapshot.value == nil)
    }

    @Test func aDifferentRoleOrDuplicateSelectionNeverYieldsAPartialPair() async throws {
        let setup = try await setup()
        for ids in [[setup.first, setup.unrelated], [setup.first, setup.first]] {
            let compare = RoleCandidateComparisonModel(
                context: setup.context, roleID: setup.role, candidateIDs: ids
            )
            await compare.load()
            #expect(compare.snapshot.value == nil && compare.snapshot.problem != nil)
        }
    }

    @Test func revokedCandidateReadClearsTheEntireComparison() async throws {
        let setup = try await setup()
        let compare = RoleCandidateComparisonModel(
            context: setup.context, roleID: setup.role, candidateIDs: [setup.first, setup.second]
        )
        await compare.load()
        #expect(compare.snapshot.value != nil)
        await setup.signedIn.server.setReach("candidates", "none", for: .owner)
        await setup.signedIn.server.setReach("pipeline", "none", for: .owner)
        await compare.load()
        #expect(compare.snapshot.value == nil && compare.snapshot.problem?.kind == .denied)
    }

    @Test func noPayAuthorityRetainsNoSalaryValueOrField() async throws {
        let setup = try await setup()
        let compare = RoleCandidateComparisonModel(
            context: setup.context, roleID: setup.role, candidateIDs: [setup.first, setup.second]
        )
        await setup.signedIn.server.setReach("payroll", "none", for: .owner)
        await compare.load()
        let current = try #require(compare.snapshot.value)
        #expect(!current.payVisible && current.first.expectedSalary == nil && current.second.expectedSalary == nil)
        #expect(!current.fields(differencesOnly: false).contains(.expectedSalary))
    }

    @Test func withoutCurrentCandidateDestinationNoRecordIsRead() async throws {
        let setup = try await setup()
        let held = try await setup.signedIn.context(features: [.hiring], destinations: [.management(.roles)])
        let before = await setup.signedIn.server.requests.count
        let review = RoleCandidateReviewModel(context: held, roleID: setup.role)
        await review.reload()
        let compare = RoleCandidateComparisonModel(
            context: held,
            roleID: setup.role,
            candidateIDs: [setup.first, setup.second]
        )
        await compare.load()
        #expect(!review.hasCurrentRead && compare.snapshot.value == nil)
        #expect(await setup.signedIn.server.requests.count == before)
    }
}
