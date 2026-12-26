import CoreContracts
@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Run-scoped payslip delivery review")
struct PayrollDeliveryTriageTests {
    private func run() async throws -> (SignedIn, PayrollRunModel) {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: ["payroll"]))
        let context = try await signedIn.context(features: [.payroll], destinations: [.management(.payrollRuns)])
        let id = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000701"))
        let model = PayrollRunModel(context: context, id: id)
        await model.refreshDelivery()
        return (signedIn, model)
    }

    @Test func exactRunCanFilterByRecordedDeliveryStateAndNameWithoutSending() async throws {
        let (signedIn, model) = try await run()
        let snapshot = try #require(model.currentDeliveryTriage)
        #expect(snapshot.isPartial == false && snapshot.runPeople == 3)
        #expect(snapshot.count(.sent) == 1 && snapshot.count(.failed) == 1 && snapshot.count(.pending) == 1)
        #expect(snapshot.count(.unknown) == 0)
        let first = try #require(snapshot.items.first)
        let name = try #require(first.name)
        #expect(snapshot.rows(filter: .all, search: name).contains { $0.id == first.id })
        #expect(snapshot.rows(filter: .all, search: first.id.uuidString).isEmpty)
        #expect(await signedIn.server.writeKeys.isEmpty)
    }

    @Test func aPartialResponseIsNotTheWholePayrollAndUnknownIsNotPending() async throws {
        let (_, model) = try await run()
        let detail = try #require(model.detail.value)
        let answer = try #require(model.delivery.value)
        let original = try #require(answer.items.first)
        let unknown = PayrollDelivery.Item(
            id: original.id, employeeID: original.employeeID, name: original.name,
            status: .other, sentAt: original.sentAt
        )
        let partial = PayrollDelivery(
            runID: detail.id, period: detail.period, total: 1, sent: 0, pending: 1, failed: 0, items: [unknown]
        )
        let snapshot = try #require(PayrollDeliveryTriage(run: detail, delivery: partial))
        #expect(snapshot.isPartial && snapshot.items.count == 1 && snapshot.runPeople == 3)
        #expect(snapshot.count(.pending) == 0 && snapshot.count(.unknown) == 1)
        let noRows = PayrollDelivery(
            runID: detail.id, period: detail.period, total: 0, sent: 0, pending: 0, failed: 0, items: []
        )
        let emptySubset = try #require(PayrollDeliveryTriage(run: detail, delivery: noRows))
        #expect(emptySubset.isPartial && emptySubset.items.isEmpty)
    }

    @Test func wrongRunPeriodOrEmployeeNeverShowsItsDeliveryRows() async throws {
        let (_, model) = try await run()
        let detail = try #require(model.detail.value)
        let answer = try #require(model.delivery.value)
        let row = try #require(answer.items.first)
        let wrongEmployee = PayrollDelivery.Item(
            id: row.id, employeeID: UUID(), name: row.name, status: row.status, sentAt: row.sentAt
        )
        for invalid in [
            PayrollDelivery(
                runID: UUID(), period: detail.period, total: answer.total, sent: answer.sent,
                pending: answer.pending, failed: answer.failed, items: answer.items
            ),
            PayrollDelivery(
                runID: detail.id, period: "2000-01", total: answer.total, sent: answer.sent,
                pending: answer.pending, failed: answer.failed, items: answer.items
            ),
            PayrollDelivery(
                runID: detail.id, period: detail.period, total: 1, sent: 1,
                pending: 0, failed: 0, items: [wrongEmployee]
            ),
        ] {
            #expect(PayrollDeliveryTriage(run: detail, delivery: invalid) == nil)
        }
    }

    @Test func lossOfGrantClearsRunAndDelivery() async throws {
        let (signedIn, model) = try await run()
        #expect(model.currentDeliveryTriage != nil)
        await signedIn.server.setReach("payroll", "none", for: .owner)
        await model.refreshDelivery()
        #expect(model.currentDeliveryTriage == nil && model.detail.value == nil && model.delivery.value == nil)
        #expect(await signedIn.server.writeKeys.isEmpty)
    }

    @Test func refreshFailureDropsOldRecipientsAndCanRecover() async throws {
        let (signedIn, model) = try await run()
        await signedIn.server.failNext("/delivery", .offline)
        await model.refreshDelivery()
        #expect(model.currentDeliveryTriage == nil && model.delivery.value == nil)
        await model.refreshDelivery()
        #expect(model.currentDeliveryTriage?.items.count == 3 && model.delivery.problem == nil)
    }
}
