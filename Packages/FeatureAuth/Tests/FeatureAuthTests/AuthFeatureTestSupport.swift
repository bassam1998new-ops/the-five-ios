import CoreAuth
import CoreNetwork
@testable import FeatureAuth
import Foundation

enum FixtureValues {
    static let userID = "11111111-1111-4111-8111-111111111111"
    static let organizationID = "22222222-2222-4222-8222-222222222222"
    static let factorID = "verified-factor"
    static let initialAccess = "unit-initial-access"
    static let refresh = "unit-initial-refresh"
    static let verifiedAccess = "unit-verified-access"
    static let verifiedRefresh = "unit-verified-refresh"
}

@MainActor
struct Fixture {
    let model: AuthFeatureModel
    let store: TestRefreshStore
    let workflow: FakeAuthWorkflow
    let session: AuthSession

    init(gate: SessionTransportFailure? = nil) {
        store = TestRefreshStore()
        workflow = FakeAuthWorkflow()
        session = AuthSession(store: store, transport: FakeSessionTransport(gate: gate))
        model = AuthFeatureModel(session: session, workflow: workflow)
    }

    func fillSignIn() {
        model.email = "employee" + "@" + "example.invalid"
        model.password = "x"
    }
}

final class TestRefreshStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var clearsFail = false

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        lock.withLock { value = refreshToken }
    }

    func clear() throws {
        try lock.withLock {
            guard !clearsFail else { throw RefreshCredentialStoreError.unavailable }
            value = nil
        }
    }

    func failClears(_ fail: Bool) {
        lock.withLock { clearsFail = fail }
    }
}

struct FakeSessionTransport: SessionTransport {
    let gate: SessionTransportFailure?

    func refresh(refreshToken: String) async throws -> SessionTokens {
        throw SessionTransportFailure.unavailable
    }

    func session(accessToken: String) async throws -> SessionContext {
        if accessToken == FixtureValues.initialAccess, let gate {
            throw gate
        }
        return SessionContext(
            userID: FixtureValues.userID,
            sessionID: "33333333-3333-4333-8333-333333333333",
            organizationID: FixtureValues.organizationID,
            personID: "44444444-4444-4444-8444-444444444444",
            isActive: true
        )
    }

    func signOut(accessToken: String) async throws {}
}

actor FakeAuthWorkflow: AuthWorkflowServing {
    private(set) var signInCount = 0
    private(set) var factorCount = 0
    private(set) var verifyCount = 0
    private(set) var resetCount = 0
    private var signInFailure: AuthWorkflowFailure?
    private var verifyFailure: AuthWorkflowFailure?
    private var availableFactors = [AuthMFAFactor(id: FixtureValues.factorID, friendlyName: nil)]
    private var holdSignIn = false
    private var holdVerify = false
    private var holdFactors = false
    private var factorsContinuation: CheckedContinuation<[AuthMFAFactor], Never>?
    private var factorsWaiter: CheckedContinuation<Void, Never>?
    private var signInContinuation: CheckedContinuation<AuthSignInReceipt, Never>?
    private var verifyContinuation: CheckedContinuation<SessionTokens, Never>?
    private var signInWaiter: CheckedContinuation<Void, Never>?
    private var verifyWaiter: CheckedContinuation<Void, Never>?

    func signIn(email: String, password: String) async throws -> AuthSignInReceipt {
        signInCount += 1
        if let signInFailure {
            throw signInFailure
        }
        if holdSignIn {
            return await withCheckedContinuation { continuation in
                signInContinuation = continuation
                signInWaiter?.resume()
                signInWaiter = nil
            }
        }
        return Self.receipt
    }

    func acceptTerms(challenge: SessionChallengeCredential) async throws {}

    func factors(challenge: SessionChallengeCredential) async throws -> [AuthMFAFactor] {
        factorCount += 1
        if holdFactors {
            return await withCheckedContinuation { continuation in
                factorsContinuation = continuation
                factorsWaiter?.resume()
                factorsWaiter = nil
            }
        }
        return availableFactors
    }

    func verify(challenge: SessionChallengeCredential, factorID: String, code: String) async throws -> SessionTokens {
        verifyCount += 1
        if let verifyFailure {
            throw verifyFailure
        }
        if holdVerify {
            return await withCheckedContinuation { continuation in
                verifyContinuation = continuation
                verifyWaiter?.resume()
                verifyWaiter = nil
            }
        }
        return Self.rotated
    }

    func requestPasswordReset(email: String) async throws {
        resetCount += 1
    }

    func setSignInFailure(_ failure: AuthWorkflowFailure?) {
        signInFailure = failure
    }

    func setVerifyFailure(_ failure: AuthWorkflowFailure?) {
        verifyFailure = failure
    }

    func setFactors(_ factors: [AuthMFAFactor]) {
        availableFactors = factors
    }

    func suspendFactors() {
        holdFactors = true
    }

    func waitForSuspendedFactors() async {
        if factorsContinuation == nil {
            await withCheckedContinuation { factorsWaiter = $0 }
        }
    }

    func completeSuspendedFactors() {
        factorsContinuation?.resume(returning: availableFactors)
        factorsContinuation = nil
        holdFactors = false
    }

    func suspendSignIn() {
        holdSignIn = true
    }

    func suspendVerify() {
        holdVerify = true
    }

    func waitForSuspendedSignIn() async {
        if signInContinuation == nil {
            await withCheckedContinuation { signInWaiter = $0 }
        }
    }

    func waitForSuspendedVerify() async {
        if verifyContinuation == nil {
            await withCheckedContinuation { verifyWaiter = $0 }
        }
    }

    func completeSuspendedSignIn() {
        signInContinuation?.resume(returning: Self.receipt)
        signInContinuation = nil
        holdSignIn = false
    }

    func completeSuspendedVerify() {
        verifyContinuation?.resume(returning: Self.rotated)
        verifyContinuation = nil
        holdVerify = false
    }

    private static var receipt: AuthSignInReceipt {
        AuthSignInReceipt(
            tokens: SessionTokens(
                accessToken: FixtureValues.initialAccess,
                refreshToken: FixtureValues.refresh,
                expiresIn: 3600
            ),
            userID: FixtureValues.userID
        )
    }

    private static var rotated: SessionTokens {
        SessionTokens(
            accessToken: FixtureValues.verifiedAccess,
            refreshToken: FixtureValues.verifiedRefresh,
            expiresIn: 3600
        )
    }
}
