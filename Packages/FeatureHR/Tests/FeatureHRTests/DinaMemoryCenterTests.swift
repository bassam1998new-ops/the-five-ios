import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Dina memory center")
struct DinaMemoryCenterTests {
    private func setup(language: FiveAppLanguage = .english) async throws -> (SignedIn, DinaMemoryModel) {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["dina"]))
        let base = try await owner.context(features: [.dina])
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: base.space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations, features: base.features,
            language: language, open: base.open, report: base.report, account: base.account
        )
        return (owner, DinaMemoryModel(context: context))
    }

    @Test func privateActionsRequireFreshReadableScopeAndExactReviewedText() async throws {
        let (owner, model) = try await setup()
        model.draft = "Short instructions"
        #expect(!model.canAdd)
        await model.add()
        await model.load()
        #expect(model.canAdd)
        await model.add("Different instruction")
        #expect(await owner.server.writeKeys.isEmpty)
        let mine = try #require(model.memories.value?.first { $0.owner == .personal })
        await owner.server.failNext("/v1/dina/memories", .offline)
        await model.load()
        #expect(model.memories.value != nil && !model.canAdd && !model.canForget(mine))
        await model.add()
        await model.forget(mine)
        #expect(await owner.server.requests.allSatisfy { !$0.hasPrefix("DELETE /v1/dina/memories") })
        #expect(await owner.server.writeKeys.isEmpty)
        await model.load()
        #expect(model.canAdd && model.canForget(mine))
    }

    @Test func companyIsASeparateReadOnlyScopeAndSearchOnlyUsesReturnedRows() async throws {
        let (owner, model) = try await setup()
        await model.load()
        await model.select(.company)
        let company = try #require(model.memories.value?.first)
        #expect(company.owner == .company && model.memories.value?.count == 1)
        model.draft = "Company instruction"
        #expect(!model.canAdd && !model.canForget(company))
        let requests = await owner.server.requests
        model.query = "  SUNDAY  "
        #expect(model.visible([company]).map(\.id) == [company.id])
        model.query = "missing text"
        #expect(model.visible([company]).isEmpty)
        await model.add()
        await model.forget(company)
        #expect(await owner.server.requests == requests)
        await model.select(.personal)
        #expect(model.query.isEmpty)
        #expect(model.memories.value?.allSatisfy { $0.owner == .personal } == true)
    }

    @Test func confirmedAdditionDoesNotPretendAFailedReadBackWasFresh() async throws {
        let (owner, model) = try await setup()
        await model.load()
        model.draft = "Verified receipt"
        // The POST returns its real receipt, but the following GET fails.
        await owner.server.failNext("/v1/dina/memories", .offline, skipping: 1)
        await model.add()
        #expect(model.addition.isSaved && model.notice == model.copy("memory.savedNotListed"))
        #expect(!model.current && !model.canAdd && model.memories.problem != nil)
        #expect(await owner.server.writeKeys.count == 1)
        await model.load()
        #expect(model.current && model.memories.value?.filter { $0.text == "Verified receipt" }.count == 1)
    }

    @Test func forgottenMemoryMustStillBeThePreviouslyReviewedRecord() async throws {
        let (owner, model) = try await setup()
        await model.load()
        let mine = try #require(model.memories.value?.first { $0.owner == .personal })
        _ = await owner.api.deleteDinaMemory(owner.scope, key: UUID(), id: mine.id)
        let before = await owner.server.requests.filter { $0.hasPrefix("DELETE /v1/dina/memories") }.count
        await model.forget(mine)
        #expect(model.notice == model.copy("memory.changed"))
        let after = await owner.server.requests.filter { $0.hasPrefix("DELETE /v1/dina/memories") }.count
        #expect(after == before && !model.canForget(mine))
    }

    @Test(arguments: [true, false])
    func uncertainRemovalChecksWithoutRepeatingTheDelete(committed: Bool) async throws {
        let (owner, model) = try await setup()
        await model.load()
        let mine = try #require(model.memories.value?.first { $0.owner == .personal })
        await owner.server.failNext("/v1/dina/memories/\(mine.id.uuidString.lowercased())",
                                    committed ? .answerLost : .offline)
        await model.forget(mine)
        #expect(model.pendingRemoval == mine.id && model.notice == nil && !model.canForget(mine))
        await model.checkRemoval()
        #expect(model.pendingRemoval == nil)
        #expect(model.notice == model.copy(committed ? "memory.noLongerListed" : "memory.stillListed"))
        let deletes = await owner.server.requests.filter { $0.hasPrefix("DELETE /v1/dina/memories") }
        #expect(deletes.count == 1, "The check must be GET only, never another DELETE.")
        #expect(model.canForget(mine) != committed)
    }

    @Test func revocationBetweenReviewAndForgetRetiresAllPersonalTextWithoutSending() async throws {
        let (owner, model) = try await setup()
        await model.load()
        let mine = try #require(model.memories.value?.first { $0.owner == .personal })
        model.draft = "private"
        model.query = "private search"
        await owner.server.setReach("ai", "none", for: .owner)
        await model.forget(mine)
        #expect(model.isRetired && model.memories.value == nil && model.memories.problem?.kind == .denied)
        #expect(model.draft.isEmpty && model.query.isEmpty && !model.canForget(mine) && !model.canAdd)
        #expect(await owner.server.requests.allSatisfy { !$0.hasPrefix("DELETE /v1/dina/memories") })
    }

    @Test(arguments: [FiveAppLanguage.english, .arabic])
    func scopedReviewKeepsLanguageDirectionAndExplicitPersonalText(language: FiveAppLanguage) async throws {
        let (_, model) = try await setup(language: language)
        await model.load()
        let text = language == .arabic ? "أفضل التقارير المختصرة" : "Prefer short reports"
        model.draft = text
        await model.add(text)
        #expect(model.notice == model.copy("memory.added") && model.draft.isEmpty)
        await model.select(.personal)
        model.query = text
        #expect(model.visible(model.memories.value ?? []).map(\.text) == [text])
        #expect(model.copy("memory.scope.personal") == (language == .arabic ? "الشخصية" : "Personal"))
        #expect(language.layoutDirection == (language == .arabic ? .rightToLeft : .leftToRight))
    }
}
