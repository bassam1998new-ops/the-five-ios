import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Read-only payroll roster and profile")
struct PayrollRosterTests {
    private func roster(withNames: Bool = true) async throws -> (SignedIn, PayrollEmployeesModel) {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["payroll", "people"]))
        var destinations: Set<HRSpaceDestination> = [.management(.payrollEmployees)]
        if withNames { destinations.insert(.management(.people)) }
        let context = HRFeatureContext(
            scope: owner.scope, api: owner.api, space: .management, organizationName: "Sample",
            employeeID: nil, destinations: destinations, features: [.payroll, .people], language: .english,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        let model = PayrollEmployeesModel(context: context, pageSize: 2)
        await model.load()
        return (owner, model)
    }

    @Test func loadedCountAndFiltersNeverPretendToCoverUnloadedProfiles() async throws {
        let (_, model) = try await roster()
        #expect(model.employees.value?.items.count == 2)
        #expect(model.employees.value?.total == 4 && model.employees.value?.hasMore == true)
        model.filter = .review
        #expect(model.shown.isEmpty)
        await model.loadMore()
        #expect(model.employees.value?.items.count == 4 && model.employees.value?.hasMore == false)
        #expect(model.shown.map(\.enrollment) == [.pending])
        model.filter = .all
        let profile = try #require(model.shown.first)
        model.search = try #require(model.names[profile.employeeID])
        #expect(model.shown.contains { $0.id == profile.id })
        model.search = UUID().uuidString
        #expect(model.shown.isEmpty)
    }

    @Test func exactSelectedProfileIsRefetchedFromItsOwnPage() async throws {
        let (owner, model) = try await roster()
        await model.loadMore()
        let row = try #require(model.employees.value?.items.last)
        let selection = try #require(model.selection(for: row))
        #expect(selection.page == 2 && selection.id != selection.employeeID)
        let summary = try await model.readProfile(selection).get()
        #expect(summary.id == row.id && summary.employeeID == row.employeeID)
        #expect(summary.name == model.names[row.employeeID])
        #expect(summary.calculation == .monthly)
        #expect(await owner.server.writeKeys.isEmpty)
        let wrong = PayrollProfileSelection(id: row.id, employeeID: UUID(), page: selection.page)
        guard case let .failure(problem) = await model.readProfile(wrong) else {
            Issue.record("A different employee was presented as this one")
            return
        }
        #expect(problem.kind == .notFound)
    }

    @Test func withoutPeopleGrantNoNamesOrPeopleRequests() async throws {
        let (owner, model) = try await roster(withNames: false)
        let row = try #require(model.employees.value?.items.first)
        let detail = try await model.readProfile(#require(model.selection(for: row))).get()
        #expect(detail.name == nil && model.names.isEmpty)
        #expect(await !owner.server.requests.contains { $0.contains("/v1/people") })
    }

    @Test func payrollDenialClearsPreviouslyVisibleProfilesAndNames() async throws {
        let (owner, model) = try await roster()
        let row = try #require(model.employees.value?.items.first)
        let selection = try #require(model.selection(for: row))
        await owner.server.setReach("payroll", "none", for: .owner)
        guard case let .failure(problem) = await model.readProfile(selection) else {
            Issue.record("Pay profile survived a revoked payroll grant")
            return
        }
        #expect(problem.kind == .denied && model.employees.value == nil && model.names.isEmpty)
        #expect(model.selection(for: row) == nil)
    }

    @Test func aFailedPageDoesNotPretendRosterIsComplete() async throws {
        let (owner, model) = try await roster()
        await owner.server.failNext("/payroll/employees", .offline)
        await model.loadMore()
        #expect(model.moreProblem?.kind == .unreachable)
        #expect(model.employees.value?.hasMore == true && model.employees.value?.items.count == 2)
        await model.load()
        #expect(model.moreProblem == nil)
        await model.loadMore()
        #expect(model.employees.value?.items.count == 4)
    }
}
