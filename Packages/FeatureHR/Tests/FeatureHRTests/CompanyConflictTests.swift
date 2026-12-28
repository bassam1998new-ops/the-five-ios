import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Company settings conflict review")
struct CompanyConflictTests {
    private func owner() async throws -> (SignedIn, CompanyModel) {
        let features: Set<HRServerFeature> = [.company]
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await signedIn.context(features: features)
        let model = CompanyModel(context: context)
        await model.load()
        return (signedIn, model)
    }

    private func externalEdit(_ user: SignedIn, _ values: [CompanyField: String]) async throws {
        let current = try await user.api.companySettings(user.scope).get()
        _ = try await user.api.updateCompanySettings(
            user.scope, key: UUID(), CompanyChange(values: values, stamp: current.stamp)
        ).get()
    }

    @Test func disjointChangesRequireAnotherSaveAndBothArePreserved() async throws {
        let (user, model) = try await owner()
        model.draft[.taxId] = "123"
        try await externalEdit(user, [.industry: "Retail"])
        await model.save()
        #expect(model.write.problem?.kind == .conflict)
        #expect(model.conflicts.isEmpty && model.changes == [.taxId: "123"])
        let before = await user.server.writeKeys
        #expect(before.count == 2)
        await model.save()
        let keys = await user.server.writeKeys
        #expect(keys.count == 3 && keys[1] != keys[2])
        let current = try await user.api.companySettings(user.scope).get()
        #expect(current[.industry] == "Retail" && current[.taxId] == "123")
    }

    @Test func sameFieldRequiresExplicitChoiceAndSurvivesDisjointRefresh() async throws {
        let (user, model) = try await owner()
        model.draft[.industry] = "My industry"
        try await externalEdit(user, [.industry: "New industry"])
        await model.save()
        #expect(model.conflicts == [.industry] && model.draft[.industry] == "My industry")
        try await externalEdit(user, [.taxId: "789"])
        await model.load()
        #expect(model.conflicts == [.industry])
        let before = await user.server.writeKeys
        await model.save()
        #expect(await user.server.writeKeys == before)
        model.resolve(.industry, keepMine: true)
        #expect(model.conflicts.isEmpty)
        #expect(await user.server.writeKeys == before, "review alone never writes")
        await model.save()
        let current = try await user.api.companySettings(user.scope).get()
        #expect(current[.industry] == "My industry" && current[.taxId] == "789")
    }

    @Test func useCurrentDiscardsOnlyTheConflictingField() async throws {
        let (user, model) = try await owner()
        model.draft[.industry] = "My industry"
        model.draft[.taxId] = "456"
        try await externalEdit(user, [.industry: "New industry"])
        await model.load()
        #expect(model.conflicts == [.industry])
        model.resolve(.industry, keepMine: false)
        #expect(model.changes == [.taxId: "456"] && model.conflicts.isEmpty)
        await model.save()
        let current = try await user.api.companySettings(user.scope).get()
        #expect(current[.industry] == "New industry" && current[.taxId] == "456")
    }

    @Test func heldWebSpecificFieldsNeverEnterTheNativeWrite() async throws {
        let (user, model) = try await owner()
        let original = try #require(model.settings.value)
        model.draft[.currency] = "USD"
        model.draft[.financialYearStart] = "04-01"
        model.draft[.emailFromName] = "Sample Sender"
        let reply = "reply"
        model.draft[.emailReplyTo] = "\(reply)@example.invalid"
        model.draft[.taxId] = "456"
        #expect(model.changes == [.taxId: "456"])
        await model.save()
        let current = try await user.api.companySettings(user.scope).get()
        for field in [CompanyField.currency, .financialYearStart, .emailFromName, .emailReplyTo] {
            #expect(current[field] == original[field])
        }
        #expect(current[.taxId] == "456")
    }

    @Test func failedRefreshCannotAuthorizeReplayButRecoveryUsesSameKey() async throws {
        let (user, model) = try await owner()
        model.draft[.taxId] = "456"
        await user.server.failNext("/v1/company/settings", .answerLost)
        await model.save()
        #expect(model.write.unconfirmedDraft != nil)
        let first = await user.server.writeKeys
        await user.server.failNext("/v1/company/settings", .offline)
        await model.save()
        #expect(!model.canWrite && model.write.unconfirmedDraft != nil)
        #expect(await user.server.writeKeys == first)
        await model.save()
        let keys = await user.server.writeKeys
        #expect(keys.count == 2 && keys[0] == keys[1])
        #expect(model.write.isSaved && model.changes.isEmpty)
    }

    @Test func revokedPermissionRetiresPendingWriteBeforeReplay() async throws {
        let (user, model) = try await owner()
        model.draft[.taxId] = "456"
        await user.server.failNext("/v1/company/settings", .answerLost)
        await model.save()
        #expect(model.write.unconfirmedDraft != nil)
        let first = await user.server.writeKeys
        await user.server.setReach("settings", "none", for: .owner)
        await model.save()
        #expect(!model.canWrite && model.settings.problem?.kind == .denied)
        #expect(model.settings.value == nil && model.write.unconfirmedDraft == nil && model.draft.isEmpty)
        #expect(await user.server.writeKeys == first)
    }
}
