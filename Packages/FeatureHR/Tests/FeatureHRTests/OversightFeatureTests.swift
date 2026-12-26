import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Testing

@MainActor
@Suite("Finance, reports and audit pages")
struct OversightFeatureTests {
    private func page(_ features: Set<HRServerFeature>,
                      destinations: Set<HRSpaceDestination> = []) async throws -> (SignedIn, HRFeatureContext)
    {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        return try await (signedIn, signedIn.context(features: features, destinations: destinations))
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
        let (_, context) = try await page([.reports, .payroll], destinations: [.management(.payrollOverview)])
        let model = ReportsModel(context: context)
        await model.load()
        let groups = ReportsModel.groups(model.reports.value ?? [])
        #expect(groups.map(\.category) == [.people, .finance, .operations, .compliance])
        #expect(!groups.flatMap(\.entries).contains { $0.key == .assets })
    }

    @Test func reportsOnlyNeverDisplaysPayrollReportCounts() async throws {
        let (_, context) = try await page([.reports, .payroll])
        let model = ReportsModel(context: context)
        await model.load()
        #expect(model.reports.value?.contains { $0.key == .payrollSummary } == false)
        #expect(ReportsModel.groups(model.reports.value ?? []).map(\.category) == [.people, .operations, .compliance])
    }

    @Test func loadedSearchNeverClaimsOlderEntriesUntilTheyHaveBeenFetched() async throws {
        let (signedIn, context) = try await page([.audit])
        let model = AuditModel(context: context)
        await model.load()
        let first = try #require(model.log.value)
        let requests = await signedIn.server.requests
        #expect(model.rows(first, search: "  SAMPLE CHANGE 60 ").isEmpty)
        #expect(await signedIn.server.requests == requests)
        await model.loadMore()
        let second = try #require(model.log.value)
        #expect(model.rows(second, search: "  SAMPLE CHANGE 60 ").count == 1)
        #expect(model.rows(second, search: "employee.archive").isEmpty) // raw action codes are not searched
    }

    @Test func duplicateRowsAdvanceTheConsumedOffsetWithoutHidingOlderHistory() async throws {
        let (_, context) = try await page([.audit])
        let model = AuditModel(context: context)
        await model.load()
        let first = try #require(model.log.value)
        var pagination = AuditPagination()
        let started = pagination.first(first)
        #expect(pagination.nextOffset == 50)
        let overlap = AuditPage(entries: Array(first.entries.prefix(10)), hasMore: true)
        let repeated = pagination.append(overlap, to: started)
        #expect(repeated.entries.count == 50 && repeated.hasMore)
        #expect(pagination.nextOffset == 60)
    }

    @Test func detailUsesCurrentAuthorizedEntryRatherThanRetainingOldSnapshot() async throws {
        let (signedIn, context) = try await page([.audit])
        let model = AuditModel(context: context)
        await model.load()
        let entry = try #require(model.log.value?.entries.first)
        #expect(model.entry(entry.id) == entry)
        await model.apply(AuditFilter(entity: "org"))
        #expect(model.entry(entry.id) == nil)
        await model.apply(AuditFilter())
        await signedIn.server.setReach("audit", "none", for: .owner)
        await model.loadMore()
        #expect(model.entry(entry.id) == nil && model.log.value == nil)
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
