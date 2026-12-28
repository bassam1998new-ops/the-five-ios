import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

private final class Value: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String

    init(_ value: String) {
        stored = value
    }

    var text: String {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private struct FixedSource: PushTokenSource {
    let token: Value

    func currentToken() async -> String? {
        token.text
    }
}

@Suite("Push address")
struct PushRegistrationTests {
    private let device = UUID()

    private func install(_ language: Value) -> PushRegistration.Install {
        let id = device
        return PushRegistration.Install(
            appID: .staging, build: 7, deviceID: { id }, language: { language.text }
        )
    }

    private func pushRequests(_ server: PreviewServer) async -> [String] {
        await server.requests.filter { $0.contains("/push/") }
    }

    @Test func withoutATokenSourceNothingIsSent() async throws {
        let me = try await SignedIn(.employee)
        let push = PushRegistration(api: me.api, source: nil, install: install(Value("en")))
        await push.signedIn(me.scope)
        await push.refresh()
        await push.willSignOut()
        #expect(await pushRequests(me.server).isEmpty)
    }

    @Test func registersOncePerContentAndRemovesBeforeSignOut() async throws {
        let me = try await SignedIn(.employee)
        let language = Value("en")
        let token = Value(String(repeating: "a", count: 40))
        let push = PushRegistration(api: me.api, source: FixedSource(token: token), install: install(language))
        await push.signedIn(me.scope)
        await push.refresh()
        #expect(await pushRequests(me.server) == ["PUT /v1/push/tokens"])
        language.text = "ar"
        await push.refresh()
        token.text = String(repeating: "b", count: 40)
        await push.refresh()
        await push.willSignOut()
        await push.refresh()
        let path = "/v1/push/tokens/\(device.uuidString.lowercased())"
        #expect(await pushRequests(me.server) == [
            "PUT /v1/push/tokens", "PUT /v1/push/tokens", "PUT /v1/push/tokens", "DELETE " + path,
        ])
    }

    @Test func aLostAnswerKeepsItsKeyForTheNextTry() async throws {
        let me = try await SignedIn(.employee)
        let push = PushRegistration(
            api: me.api, source: FixedSource(token: Value(String(repeating: "a", count: 40))),
            install: install(Value("en"))
        )
        await me.server.failNext("/v1/push/tokens", .answerLost)
        await push.signedIn(me.scope)
        await push.refresh()
        await push.refresh()
        let keys = await me.server.writeKeys
        #expect(keys.count == 2, "the repeat confirmed it, so nothing more is sent")
        #expect(Set(keys).count == 1)
    }

    @Test func theInstallIdStaysTheSame() {
        let suite = "push-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let first = PushRegistration.installationID(suite: suite)
        #expect(PushRegistration.installationID(suite: suite) == first)
    }
}
