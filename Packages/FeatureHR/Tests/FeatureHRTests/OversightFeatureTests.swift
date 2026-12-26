import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Testing

@MainActor
@Suite("Finance, reports and audit pages")
struct OversightFeatureTests {
    private func page(_ features: Set<HRServerFeature>) async throws -> (SignedIn, HRFeatureContext) {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        return try await (signedIn, signedIn.context(features: features))
    }

    @Test func losingAccessClearsTheAmounts() async throws {
        let (signedIn, context) = try await page([.finance])
        let model = FinanceModel(context: context)
        await model.load()
        #expect(model.summary.value != nil)
        await signedIn.server.setReach("finance", "none", for: .owner)
        await model.load()
        #expect(model.summary.value == nil)
        #expect(model.summary.problem?.kind == .denied)
    }

    @Test func aLostConnectionKeepsTheAmountsAndSaysSo() async throws {
        let (signedIn, context) = try await page([.finance])
        let model = FinanceModel(context: context)
        await model.load()
        await signedIn.server.failNext("finance", .offline)
        await model.load()
        #expect(model.summary.value != nil)
        #expect(model.summary.problem?.kind == .unreachable)
    }

    @Test func onlyOfferedReportsAreListed() async throws {
        let (_, context) = try await page([.reports])
        let model = ReportsModel(context: context)
        await model.load()
        let groups = ReportsModel.groups(model.reports.value ?? [])
        #expect(groups.map(\.category) == [.people, .finance, .operations, .compliance])
        #expect(!groups.flatMap(\.entries).contains { $0.key == .assets })
    }

    @Test func olderEntriesAreAddedOnceAndAFailureKeepsTheList() async throws {
        let (signedIn, context) = try await page([.audit])
        let model = AuditModel(context: context)
        await model.load()
        await signedIn.server.failNext("audit", .offline)
        await model.loadMore()
        #expect(model.log.value?.entries.count == 50)
        #expect(model.moreProblem?.kind == .unreachable)
        await model.loadMore()
        let entries = model.log.value?.entries ?? []
        #expect(entries.count == 60 && Set(entries.map(\.id)).count == 60)
        #expect(model.log.value?.hasMore == false)
    }

    @Test func aFilterStartsANewListAndLostAccessEmptiesIt() async throws {
        let (signedIn, context) = try await page([.audit])
        let model = AuditModel(context: context)
        await model.load()
        await model.apply(AuditFilter(entity: "org"))
        #expect(model.log.value?.entries.count == 15)
        await model.apply(AuditFilter())
        await signedIn.server.setReach("audit", "none", for: .owner)
        await model.loadMore()
        #expect(model.log.value == nil)
        #expect(model.log.problem?.kind == .denied)
    }

    @Test(arguments: ["Finance", "Reports", "Audit"])
    func everyKeyHasBothLanguages(table: String) {
        let english = FiveFeatureLocalization.keys(language: .english, table: table)
        #expect(!english.isEmpty)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: table))
    }

    @Test func noCodeIsEverShown() {
        for language in [FiveAppLanguage.english, .arabic] {
            let copy = AuditCopy(language: language)
            for code in AuditCopy.entities {
                #expect(copy.entity(code) != "entity.\(code)")
            }
            for verb in AuditCopy.verbs {
                #expect(copy.text("verb.\(verb)") != "verb.\(verb)")
            }
            #expect(copy.entity("something_new") == copy.text("entity.other"))
        }
    }
}
