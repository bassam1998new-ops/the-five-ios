import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Changes confirmed without a receipt")
struct SavedEarlierFeatureTests {
    @Test func aLostLeaveDecisionIsAnnouncedAfterTheCheck() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let id = try setup.id("LV-A1F3C2")
        await setup.server.failNext("/decision", .answerLost)
        await model.decide(id, .approve)
        await model.writes[id]?.retry()
        #expect(model.notice == .decided(id, .approve))
        #expect(model.unconfirmed.isEmpty && model.item(id) == nil)
        #expect(model.payrollMonths.isEmpty, "the months are not known, so none are named")
        #expect(await setup.server.requests.suffix(3).contains("GET /v1/approvals"))
    }

    @Test func aLostPayrollStepRefusalStaysARefusal() async throws {
        let server = PreviewServer(enabling: ["payroll"])
        let owner = try await SignedIn(.owner, server: server)
        let id = UUID()
        let runs = try await owner.api.payrollRuns(owner.scope, status: .draft, page: 1, limit: 25).get()
        let run = try #require(runs.items.first)
        _ = try await owner.api.performPayrollAction(owner.scope, key: UUID(), id: run.id, .submitReview).get()
        let write = SafeWrite<UUID, PayrollActionReceipt> { _, key in
            await owner.api.performPayrollAction(owner.scope, key: key, id: run.id, .approve)
        }
        await server.failNext("/actions", .answerLost)
        await write.send(id)
        #expect(write.unconfirmedDraft == id)
        await write.retry()
        #expect(!write.isSaved && write.unconfirmedDraft == nil)
        #expect(write.problem?.kind == .denied)
    }

    @Test func aLostNewRunIsConfirmedOnceAndListed() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["payroll"]))
        let model = try await PayrollRunsModel(context: owner.context(features: [.payroll]))
        await model.load()
        await model.loadCurrency()
        model.period = model.months[0]
        let before = model.runs.value?.items.count ?? 0
        await owner.server.failNext("/v1/payroll/runs", .answerLost)
        await model.create()
        await model.write.retry()
        #expect(model.write.isSaved)
        await model.load()
        #expect(model.runs.value?.items.count == before + 1)
    }
}
