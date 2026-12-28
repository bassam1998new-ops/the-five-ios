import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("Calculating a payroll run")
@MainActor
struct PayrollCalculateTests {
    private func open(_ month: Int) async throws -> (SignedIn, PayrollRunModel) {
        let features: Set<HRServerFeature> = [.payroll, .payrollCalculate]
        let page = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await page.context(
            features: features, destinations: [.management(.payrollOverview), .management(.payrollRuns)],
            space: .management
        )
        let model = try PayrollRunModel(
            context: context, id: #require(UUID(uuidString: "00000000-0000-4000-8000-000000000\(month)"))
        )
        await model.load()
        return (page, model)
    }

    private func calculations(_ server: PreviewServer) async -> Int {
        await server.requests.filter { $0.hasSuffix("/calculate") }.count
    }

    @Test func aDraftIsCalculatedAndTheStepCarriesWhatIsShown() async throws {
        let (page, model) = try await open(703)
        #expect(model.mayCalculate)
        await model.calculate()
        #expect(model.change.isSaved)
        #expect(model.detail.value?.calculationVersion == 2)

        // Calculated again elsewhere after the person agreed: the step stops before it is sent.
        model.ask(.submitReview)
        _ = try await model.context.api.calculatePayrollRun(model.context.scope, key: UUID(), id: model.id).get()
        await model.confirm()
        #expect(model.stop == .changed)

        let stale = await model.context.api.performPayrollAction(
            model.context.scope, key: UUID(), id: model.id, .submitReview, calculation: 2
        )
        #expect(stale.failure?.kind == .conflict)
        model.ask(.submitReview)
        await model.confirm()
        #expect(model.detail.value?.status == .reviewed)
        #expect(await calculations(page.server) == 2)
    }

    @Test func aLostCalculationIsCheckedWithoutSendingAgain() async throws {
        let (page, model) = try await open(703)
        await page.server.failNext("/calculate", .answerLost)
        await model.calculate()
        #expect(model.change.unconfirmedDraft != nil)
        #expect(model.actions.isEmpty && !model.mayCalculate)

        await model.checkChange()
        #expect(model.change.unconfirmedDraft == nil)
        #expect(model.isChangeFound)
        #expect(await calculations(page.server) == 1)
    }

    @Test func unchangedFiguresAreOnlySentAgainWhenAsked() async throws {
        let (page, model) = try await open(703)
        await page.server.failNext("/calculate", .refused(status: 503, code: "service_unavailable"))
        await model.calculate()
        await model.checkChange()
        #expect(model.isChangeMissing)
        #expect(await calculations(page.server) == 1)

        await model.sendChangeAgain()
        #expect(model.change.isSaved)
        let keys = await page.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }
}

private extension Result {
    var failure: Failure? {
        if case let .failure(error) = self {
            return error
        }
        return nil
    }
}
