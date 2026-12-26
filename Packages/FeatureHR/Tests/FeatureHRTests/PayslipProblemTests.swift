import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("A problem with a payslip")
@MainActor
struct PayslipProblemTests {
    private struct Opened {
        let server: PreviewServer
        let payslips: PayslipsModel
        let ids: [UUID]
    }

    private func open() async throws -> Opened {
        let me = try await SignedIn(.employee)
        let payslips = try await PayslipsModel(context: me.context(
            features: [.payslips], destinations: [.employee(.payslips)]
        ))
        await payslips.load()
        return Opened(server: me.server, payslips: payslips, ids: (payslips.payslips.value ?? []).map(\.id))
    }

    @Test func whatWasSentAndItsAnswerAreShownOldestFirst() async throws {
        let page = try await open()
        let model = try page.payslips.problemModel(for: #require(page.ids.last))
        await model.load()
        #expect(model.problem.value?.status == .done)
        #expect(model.problem.value?.messages.map(\.isAnswer) == [false, true])
        model.compose()
        #expect(model.category == .deduction, "the next message starts on the same line")
    }

    @Test func aLostMessageIsOnlyCheckedWithTheSameKey() async throws {
        let page = try await open()
        let id = try #require(page.ids.first)
        let model = page.payslips.problemModel(for: id)
        await model.load()
        #expect(model.problem.value?.messages.isEmpty == true)
        model.compose()
        model.category = .bonus
        model.message = "  "
        #expect(model.draft == nil)
        model.message = String(repeating: "a", count: PayslipProblemDraft.limit + 1)
        #expect(model.draft == nil)
        model.message = " The bonus is missing "
        await page.server.failNext("/problem", .answerLost)
        await model.send()
        #expect(model.isWriting)
        #expect(model.write.unconfirmedDraft != nil)
        #expect(page.payslips.problemModel(for: id) === model, "leaving the page keeps what is being checked")
        model.compose()
        #expect(model.message == " The bonus is missing ")
        await model.write.retry()
        await model.sent()
        #expect(!model.isWriting)
        #expect(model.problem.value?.status == .pending)
        #expect(model.problem.value?.messages.map(\.text) == ["The bonus is missing"])
        let keys = await page.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }
}
