#if DEBUG
import CoreAuth
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct DinaWorkspaceFixtureFactoryTests {
    @Test func managementFixtureFactoryNeverAdmitsScopeOrGrants() async throws {
        let scope = fixtureScope("management")
        let authorization = DinaTestAuthorization(scope)
        let model = try #require(DinaWorkspaceModel.reviewFixture(
            authorization: authorization, scope: scope, language: .english
        ))
        await model.loadHistory()
        #expect(model.history == .idle)

        let original = admission(scope)
        model.setAccess(original)
        await model.loadHistory()
        #expect(model.visibleHistory.count == 1)

        let replacement = fixtureScope("management")
        await authorization.admit(replacement)
        model.setAccess(admission(replacement))
        await model.loadHistory()
        #expect(model.history == .unavailable)
        #expect(model.visibleHistory.isEmpty)
    }

    @Test func onlyExactManagementBearingSyntheticVariantsCanConstructTheFixture() async throws {
        var titles: [String] = []
        for variant in ["management", "linked", "limited"] {
            let scope = fixtureScope(variant)
            let authorization = DinaTestAuthorization(scope)
            let model = try #require(DinaWorkspaceModel.reviewFixture(
                authorization: authorization, scope: scope, language: .english
            ))
            model.setAccess(admission(scope))
            await model.loadHistory()
            let entry = try #require(model.visibleHistory.first)
            titles.append(entry.title)
        }
        #expect(Set(titles).count == 3)

        for variant in ["employee", "work", "denied", "unknown"] {
            let scope = fixtureScope(variant)
            let model = DinaWorkspaceModel.reviewFixture(
                authorization: DinaTestAuthorization(scope), scope: scope, language: .english
            )
            #expect(model == nil)
        }
        let mixed = SessionScope(
            userID: "sample-space-user-management", sessionID: "sample-space-session-management",
            organizationID: "sample-space-org-linked", personID: "sample-space-person-management",
            generation: UUID()
        )
        let mismatched = DinaWorkspaceModel.reviewFixture(
            authorization: DinaTestAuthorization(mixed), scope: mixed, language: .arabic
        )
        #expect(mismatched == nil)
    }

    private func fixtureScope(_ variant: String) -> SessionScope {
        SessionScope(
            userID: "sample-space-user-\(variant)", sessionID: "sample-space-session-\(variant)",
            organizationID: "sample-space-org-\(variant)", personID: "sample-space-person-\(variant)",
            generation: UUID()
        )
    }

    private func admission(_ scope: SessionScope) -> DinaReadAdmission {
        DinaReadAdmission(
            scope: scope, authorityRevision: UUID(), navigationEpoch: UUID(),
            grants: DinaReadGrants(history: .granted, artifacts: .unknown, approvalRecords: .unknown)
        )
    }
}
#endif
