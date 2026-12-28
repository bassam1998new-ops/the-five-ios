import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import Testing

private final class MemoryStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    init(_ value: String?) {
        self.value = value
    }

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        lock.withLock { value = refreshToken }
    }

    func clear() throws {
        lock.withLock { value = nil }
    }
}

/// A signed-in person on the preview server, through the real session code.
struct SignedIn {
    let server: PreviewServer
    let session: AuthSession
    let scope: SessionScope
    let api: LiveAPI

    init(_ person: PreviewPerson, server: PreviewServer = PreviewServer()) async throws {
        let connection = try #require(ServerConnection.preview(server))
        session = AuthSession(
            store: MemoryStore(person.refreshCredential), transport: connection.sessionTransport
        )
        guard case let .authorized(scope) = await session.restore() else {
            throw SessionError.signedOut
        }
        self.server = server
        self.scope = scope
        api = connection.api(authorization: session)
    }
}

@Suite("Connection and launch settings")
struct ServerConnectionTests {
    @Test(arguments: [
        nil, "", "http://api.example.invalid", "https://", "https://user:pw" + "@api.example.invalid",
        "https://api.example.invalid/path", "https://api.example.invalid?x=1", "$(FIVE_API_BASE_URL)",
    ] as [String?])
    func anUnsafeAddressMakesNoConnection(address: String?) {
        #expect(ServerConnection(address: address, build: 1, observability: Observability(), language: { "en" }) == nil)
    }

    @Test(arguments: [nil, 0, -1, 1_000_000_000] as [Int?])
    func anUnusableBuildNumberMakesNoConnection(build: Int?) {
        let connection = ServerConnection(
            address: "https://api.example.invalid", build: build, observability: Observability(), language: { "en" }
        )
        #expect(connection == nil)
    }

    @Test func onlyFeaturesTheServerTurnedOnAreEnabled() async throws {
        let connection = try #require(ServerConnection.preview(PreviewServer(enabling: ["tasks"])))
        let configuration = await connection.launchConfiguration.load()
        #expect(configuration.gate == .supported)
        #expect(configuration.enabledFeatures == ["leave", "payslips", "tasks"])
    }

    @Test func aNonadmittingConfigurationNeverCarriesFeatures() async throws {
        let server = PreviewServer(enabling: ["tasks"], maintenance: true)
        let connection = try #require(ServerConnection.preview(server))
        let answer = await connection.launchConfiguration.load()
        #expect(!answer.gate.admits && answer.enabledFeatures.isEmpty)
        let unavailable = MobileLaunchConfiguration(gate: .unavailable, enabledFeatures: ["tasks"])
        #expect(unavailable.enabledFeatures.isEmpty)
    }

    @Test func noAnswerIsUnavailableNotSupported() async throws {
        let server = PreviewServer()
        await server.failNext("/v1/config", .offline)
        let connection = try #require(ServerConnection.preview(server))
        #expect(await connection.launchConfiguration.load() == .unavailable)
    }
}

@Suite("Permission record")
struct SessionAuthorityProjectionTests {
    @Test func aRecordIsReadWithoutItsRoleName() async throws {
        let lead = try await SignedIn(.lead)
        let record = try #require(await lead.session.authority(for: lead.scope))
        #expect(record.organizationName == "Sample Company")
        #expect(record.employeeID != nil)
        #expect(record.reaches["leaves"] == .team)
        #expect(record.reaches["payroll"] == SectionReach.none)
        #expect(!record.sections.contains("payroll"))
    }

    @Test func anUnknownReachGrantsNothingAtAll() async throws {
        let server = PreviewServer()
        await server.setReach("people", "everything", for: .owner)
        let owner = try await SignedIn(.owner, server: server)
        #expect(await owner.session.authority(for: owner.scope) == nil)
    }
}

@Suite("Problems from the server")
struct APIProblemTests {
    private func problem(_ status: Int, _ code: String) throws -> APIProblem {
        let json = #"{"ok":false,"error":{"code":"\#(code)","message":" Sentence. ","requestId":"1"}}"#
        return try APIProblem(
            status: status, envelope: JSONDecoder().decode(Components.Schemas.ErrorEnvelope.self, from: Data(json.utf8))
        )
    }

    @Test func codesWinOverStatus() throws {
        #expect(try problem(409, "idempotency_conflict").kind == .keyReused)
        #expect(try problem(409, "request_in_progress").kind == .inProgress)
        #expect(try problem(503, "outcome_unknown").kind == .outcomeUnknown)
        #expect(try problem(409, "conflict").kind == .conflict)
        #expect(try problem(501, "not_available").kind == .notAvailable)
        #expect(try problem(403, "forbidden").message == "Sentence.")
    }

    @Test func onlyAnswersThatMayHaveSavedLeaveAWriteOpen() {
        for kind in [APIProblem.Kind.inProgress, .outcomeUnknown, .unreachable] {
            #expect(APIProblem(kind).leavesWriteUnconfirmed)
        }
        for kind in [APIProblem.Kind.signedOut, .denied, .invalid, .conflict, .tooMany, .notAvailable, .keyReused] {
            #expect(!APIProblem(kind).leavesWriteUnconfirmed)
        }
    }

    @Test func anUnknownErrorNeverLeaksItsText() {
        struct Secret: Error {
            let token = "secret-value"
        }
        #expect(APIProblem(Secret()) == APIProblem(.unreachable))
    }
}

@MainActor
@Suite("One safe write per user action")
struct SafeWriteTests {
    @MainActor
    private final class Backend {
        var answers: [Result<Int, APIProblem>]
        var keys: [UUID] = []

        init(_ answers: [Result<Int, APIProblem>]) {
            self.answers = answers
        }

        func answer(_ key: UUID) -> Result<Int, APIProblem> {
            keys.append(key)
            return answers.removeFirst()
        }
    }

    @Test func aLostAnswerIsCheckedWithTheSameKeyAndLocksTheDraft() async {
        let backend = Backend([.failure(.init(.unreachable)), .success(7)])
        let write = SafeWrite<String, Int> { _, key in backend.answer(key) }
        #expect(await write.send("one") == nil)
        #expect(write.unconfirmedDraft == "one")
        #expect(await write.send("two") == nil, "another request cannot start while this one is unknown")
        #expect(backend.keys.count == 1)
        write.clear()
        #expect(write.unconfirmedDraft == "one", "clearing the screen does not forget it")
        #expect(await write.retry() == 7)
        #expect(backend.keys[0] == backend.keys[1])
    }

    @Test func aRefusedKeyIsNotUsedAgain() async {
        let backend = Backend([.failure(.init(.tooMany)), .failure(.init(.invalid)), .success(1), .success(2)])
        let write = SafeWrite<String, Int> { _, key in backend.answer(key) }
        await write.send("one")
        await write.send("one")
        await write.send("changed")
        await write.send("changed")
        #expect(Set(backend.keys).count == 4, "the server would repeat a refusal, and a confirmed action is finished")
    }

    @Test func aLaterRefusalDoesNotForgetAnUnknownSend() async {
        let backend = Backend([.failure(.init(.unreachable)), .failure(.init(.tooMany)), .success(7)])
        let write = SafeWrite<String, Int> { _, key in backend.answer(key) }
        await write.send("one")
        await write.retry()
        #expect(write.unconfirmedDraft == "one", "the first send may still have been saved")
        #expect(await write.retry() == 7)
        #expect(Set(backend.keys).count == 1)
    }

    @Test func aReusedKeyIsReplaced() async {
        let backend = Backend([.failure(.init(.keyReused)), .success(1)])
        let write = SafeWrite<String, Int> { _, key in backend.answer(key) }
        await write.send("one")
        await write.send("one")
        #expect(backend.keys[0] != backend.keys[1])
    }

    @Test func aRetiredActionShowsNothingWhenItsAnswerArrives() async {
        var release: CheckedContinuation<Void, Never>?
        let write = SafeWrite<String, Int> { _, _ in
            await withCheckedContinuation { release = $0 }
            return .success(1)
        }
        let task = Task { await write.send("one") }
        while release == nil {
            await Task.yield()
        }
        write.retire()
        release?.resume()
        #expect(await task.value == nil)
        guard case .idle = write.phase else {
            Issue.record("a retired action came back")
            return
        }
    }
}
