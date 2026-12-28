@testable import CoreNetwork
@testable import FeatureHR
import Testing

@MainActor
@Suite("Retired deletion authority")
struct DeletionRetirementTests {
    private typealias DeleteAnswer = Result<AccountDeletionReceipt, APIProblem>

    /// Hold the already returned synthetic server result, not the request. This permits a
    /// deterministic authority retirement while the one original caller is still awaiting it.
    @MainActor
    private final class HeldAnswer {
        private var response: CheckedContinuation<Void, Never>?
        private var released = false

        func hold(_ result: DeleteAnswer) async -> DeleteAnswer {
            if !released, !Task.isCancelled {
                await withCheckedContinuation { response = $0 }
            }
            return result
        }

        func waitForAnswer() async -> Bool {
            for _ in 0 ..< 400 {
                if response != nil {
                    return true
                }
                do {
                    try await Task.sleep(for: .milliseconds(25))
                } catch {
                    return false
                }
            }
            return false
        }

        func release() {
            released = true
            response?.resume()
            response = nil
        }
    }

    private struct Fixture {
        let me: SignedIn
        let model: DeletionModel
        let held: HeldAnswer
    }

    private func ready() async throws -> Fixture {
        let me = try await SignedIn(.employee)
        let held = HeldAnswer()
        let access = me.api.accountDeletion(me.scope)
        let model = DeletionModel(
            access: AccountDeletionAccess(state: access.state, delete: { key in
                let result = await access.delete(key)
                return await held.hold(result)
            }),
            report: { _ in }
        )
        await model.load()
        model.typed = "DELETE"
        try #require(model.canSubmit)
        return Fixture(me: me, model: model, held: held)
    }

    @Test func aRetiredFlowMayFinishOnlyItsPreviouslySentVerifiedAnswer() async throws {
        let fixture = try await ready()
        let me = fixture.me
        let model = fixture.model
        let held = fixture.held
        let send = Task { await model.submit() }
        defer {
            held.release()
            send.cancel()
        }
        try #require(await held.waitForAnswer())
        model.retireAuthority()
        #expect(model.write.isSending && model.receipt == nil)
        #expect(model.state.value == nil && model.typed.isEmpty && !model.canSubmit)
        let requests = await me.server.requests
        await model.load()
        await model.check()
        await model.submit()
        #expect(await me.server.requests == requests)
        held.release()
        await send.value
        #expect(model.receipt?.keeps.contains("payroll") == true)
        #expect(model.authorityRetired && !model.canSubmit && model.state.value == nil)
        #expect(await me.server.writeKeys.count == 1)
    }

    @Test func discardingAnInFlightAnswerCannotBringBackAnOldReceipt() async throws {
        let fixture = try await ready()
        let me = fixture.me
        let model = fixture.model
        let held = fixture.held
        let send = Task { await model.submit() }
        defer {
            held.release()
            send.cancel()
        }
        try #require(await held.waitForAnswer())
        model.discard()
        held.release()
        await send.value
        #expect(model.receipt == nil && model.state.value == nil && model.typed.isEmpty)
        #expect(!model.canSubmit && !model.write.isSending)
        let requests = await me.server.requests
        // Even a stale caller reaching the internal writer has no access left.
        await model.write.send("DELETE")
        #expect(model.receipt == nil)
        #expect(await me.server.requests == requests)
        #expect(await me.server.writeKeys.count == 1)
    }

    @Test func aLostInFlightAnswerIsNotAReceiptAfterRetirement() async throws {
        let fixture = try await ready()
        let me = fixture.me
        let model = fixture.model
        let held = fixture.held
        await me.server.failNext("/v1/account/deletion", .answerLost)
        let send = Task { await model.submit() }
        defer {
            held.release()
            send.cancel()
        }
        try #require(await held.waitForAnswer())
        model.retireAuthority()
        held.release()
        await send.value
        #expect(model.receipt == nil && model.authorityRetired && !model.write.isSending)
        #expect(model.state.value == nil && model.typed.isEmpty && !model.canSubmit)
        let requests = await me.server.requests
        await model.check()
        await model.submit()
        #expect(await me.server.requests == requests)
        #expect(await me.server.writeKeys.count == 1)
    }
}
