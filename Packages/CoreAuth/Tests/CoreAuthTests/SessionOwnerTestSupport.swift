@testable import CoreAuth
import Foundation

final class TestRefreshStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var writeFails = false
    private var clearFails = false

    init(initial: String? = nil) {
        value = initial
    }

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        try lock.withLock {
            guard !writeFails else { throw RefreshCredentialStoreError.unavailable }
            value = refreshToken
        }
    }

    func clear() throws {
        try lock.withLock {
            guard !clearFails else { throw RefreshCredentialStoreError.unavailable }
            value = nil
        }
    }

    func failWrites() {
        lock.withLock { writeFails = true }
    }

    func failClears() {
        lock.withLock { clearFails = true }
    }

    func allowClears() {
        lock.withLock { clearFails = false }
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1000)

    func read() -> Date {
        lock.withLock { value }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { value = value.addingTimeInterval(seconds) }
    }
}

actor TestSessionService: SessionTransport {
    private let gate: TestRefreshGate?
    private let validationGate: TestRefreshGate?
    private var refreshResult: Result<SessionTokens, SessionTransportFailure>
    private let initialContext: Result<SessionContext, SessionTransportFailure>
    private let rotatedContext: Result<SessionContext, SessionTransportFailure>
    private(set) var refreshCalls = 0
    private(set) var signedOutTokens: [String] = []

    init(
        gate: TestRefreshGate? = nil,
        validationGate: TestRefreshGate? = nil,
        refreshResult: Result<SessionTokens, SessionTransportFailure> = .success(SessionOwnerTests.rotatedTokens),
        initialContext: Result<SessionContext, SessionTransportFailure> = .success(SessionOwnerTests.context),
        rotatedContext: Result<SessionContext, SessionTransportFailure> = .success(SessionOwnerTests.context)
    ) {
        self.gate = gate
        self.validationGate = validationGate
        self.refreshResult = refreshResult
        self.initialContext = initialContext
        self.rotatedContext = rotatedContext
    }

    func refresh(refreshToken: String) async throws -> SessionTokens {
        refreshCalls += 1
        if let gate {
            await gate.wait()
        }
        return try refreshResult.get()
    }

    func session(accessToken: String) async throws -> SessionContext {
        if accessToken == SessionOwnerTests.firstTokens.accessToken {
            if let validationGate {
                await validationGate.wait()
            }
            return try initialContext.get()
        }
        if accessToken == SessionOwnerTests.rotatedTokens.accessToken {
            return try rotatedContext.get()
        }
        throw SessionTransportFailure.unauthenticated
    }

    func signOut(accessToken: String) async throws {
        signedOutTokens.append(accessToken)
    }

    func setRefreshResult(_ result: Result<SessionTokens, SessionTransportFailure>) {
        refreshResult = result
    }
}

actor TestRefreshGate {
    private var started = false
    private var opened = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        started = true
        startWaiters.forEach { $0.resume() }
        startWaiters = []
        guard !opened else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func waitUntilStarted() async {
        guard !started else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func open() {
        opened = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
