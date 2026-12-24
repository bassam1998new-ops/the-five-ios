import CoreAuth
import CoreNetwork
@testable import FeatureAuth
import Foundation
import Testing

@MainActor
struct AuthFeatureModelTests {
    @Test func rejectsInvalidEmailWithoutCallingTheService() async {
        let fixture = Fixture()
        fixture.model.email = "not-an-address"
        fixture.model.password = "x"
        let result = await fixture.model.signIn()
        #expect(result == nil)
        #expect(fixture.model.emailIssue == .emailInvalid)
        let actual1 = await fixture.workflow.signInCount
        #expect(actual1 == 0)
        let actual2 = await fixture.session.state()
        #expect(actual2 == .signedOut)
    }

    @Test func allowsExistingShortPasswordAndOnlyRoutesAfterSessionValidation() async throws {
        let fixture = Fixture()
        fixture.fillSignIn()
        let admitted = await fixture.model.signIn()
        let result = try #require(admitted)
        guard case let .authorized(scope) = result else {
            Issue.record("Expected authoritative session scope.")
            return
        }
        #expect(scope.organizationID == FixtureValues.organizationID)
        #expect(scope.userID == FixtureValues.userID)
        #expect(fixture.model.step == .authorized)
        #expect(fixture.model.password.isEmpty)
        let actual3 = await fixture.workflow.signInCount
        #expect(actual3 == 1)
        let actual4 = await fixture.workflow.factorCount
        #expect(actual4 == 0)
        #expect(try fixture.store.read() == FixtureValues.refresh)
    }

    @Test func credentials401AndRateLimitRemainSignedOutWithLocalizedCategories() async {
        for failure in [AuthWorkflowFailure.invalidCredentials, .rateLimited, .unavailable] {
            let fixture = Fixture()
            await fixture.workflow.setSignInFailure(failure)
            fixture.fillSignIn()
            _ = await fixture.model.signIn()
            #expect(fixture.model.step == .signIn)
            #expect(fixture.model.failure == failure)
            #expect(fixture.model.password.isEmpty)
            let actual5 = await fixture.session.state()
            #expect(actual5 == .signedOut)
            let actual6 = await fixture.workflow.factorCount
            #expect(actual6 == 0)
        }
    }

    @Test func mfaIsGatedByRealSessionAndBadCodeKeepsChallenge() async throws {
        let fixture = Fixture(gate: .needsMFA)
        fixture.fillSignIn()
        let actual7 = await fixture.model.signIn()
        #expect(actual7 == .needsMFA)
        #expect(fixture.model.step == .mfa)
        #expect(fixture.model.factors.count == 1)
        #expect(fixture.model.selectedFactorID == FixtureValues.factorID)
        let actual8 = await fixture.workflow.factorCount
        #expect(actual8 == 1)
        fixture.model.code = "12345"
        let actual9 = await fixture.model.verify()
        #expect(actual9 == nil)
        let actual10 = await fixture.workflow.verifyCount
        #expect(actual10 == 0)
        fixture.model.code = "000001"
        await fixture.workflow.setVerifyFailure(.invalidCode)
        let actual11 = await fixture.model.verify()
        #expect(actual11 == .needsMFA)
        #expect(fixture.model.failure == .invalidCode)
        #expect(fixture.model.code.isEmpty)
        #expect(fixture.model.step == .mfa)

        await fixture.workflow.setVerifyFailure(nil)
        fixture.model.code = "246810"
        let admitted = await fixture.model.verify()
        let result = try #require(admitted)
        guard case .authorized = result else {
            Issue.record("MFA success must revalidate the rotated tokens.")
            return
        }
        #expect(fixture.model.step == .authorized)
        #expect(fixture.model.code.isEmpty)
        let actual12 = await fixture.workflow.verifyCount
        #expect(actual12 == 2)
        #expect(try fixture.store.read() == FixtureValues.verifiedRefresh)
    }

    @Test func noSupportedFactorNeverInventsOtpOrGrantsAccess() async {
        let fixture = Fixture(gate: .needsMFA)
        await fixture.workflow.setFactors([])
        fixture.fillSignIn()
        let actual13 = await fixture.model.signIn()
        #expect(actual13 == .needsMFA)
        #expect(fixture.model.step == .mfaUnavailable)
        #expect(!fixture.model.canVerify)
        let actual14 = await fixture.workflow.verifyCount
        #expect(actual14 == 0)
    }

    @Test func termsGateNeverPretendsTermsWereAccepted() async {
        let fixture = Fixture(gate: .needsTerms)
        fixture.fillSignIn()
        let actual15 = await fixture.model.signIn()
        #expect(actual15 == .needsTerms)
        #expect(fixture.model.step == .termsRequired)
        let actual16 = await fixture.workflow.factorCount
        #expect(actual16 == 0)
        let actual17 = await fixture.model.signOut()
        #expect(actual17 == .signedOut)
        #expect(fixture.model.step == .signIn)
    }

    @Test func resetRequestIsExplicitNeutralAndDoesNotEstablishSession() async {
        let fixture = Fixture()
        fixture.fillSignIn()
        await fixture.model.requestPasswordReset()
        let actual18 = await fixture.workflow.resetCount
        #expect(actual18 == 0)
        fixture.model.openPasswordReset()
        #expect(fixture.model.password.isEmpty)
        await fixture.model.requestPasswordReset()
        #expect(fixture.model.step == .resetConfirmation)
        let actual19 = await fixture.workflow.resetCount
        #expect(actual19 == 1)
        let actual20 = await fixture.workflow.signInCount
        #expect(actual20 == 0)
        let actual21 = await fixture.session.state()
        #expect(actual21 == .signedOut)
        fixture.model.backFromReset()
        #expect(fixture.model.step == .signIn)
    }

    @Test func signOutDuringAwaitedLoginRejectsLateCredentialReceipt() async throws {
        let fixture = Fixture()
        await fixture.workflow.suspendSignIn()
        fixture.fillSignIn()
        let pending = Task { await fixture.model.signIn() }
        await fixture.workflow.waitForSuspendedSignIn()
        let actual22 = await fixture.model.signOut()
        #expect(actual22 == .signedOut)
        await fixture.workflow.completeSuspendedSignIn()
        let actual23 = await pending.value
        #expect(actual23 == nil)
        let actual24 = await fixture.session.state()
        #expect(actual24 == .signedOut)
        #expect(try fixture.store.read() == nil)
        #expect(fixture.model.password.isEmpty)
    }

    @Test func externalSignOutDuringMfaVerifyRejectsLateRotatedTokens() async throws {
        let fixture = Fixture(gate: .needsMFA)
        fixture.fillSignIn()
        let actual25 = await fixture.model.signIn()
        #expect(actual25 == .needsMFA)
        await fixture.workflow.suspendVerify()
        fixture.model.code = "246810"
        let pending = Task { await fixture.model.verify() }
        await fixture.workflow.waitForSuspendedVerify()
        await fixture.session.signOut()
        await fixture.workflow.completeSuspendedVerify()
        _ = await pending.value
        let actual26 = await fixture.session.state()
        #expect(actual26 == .signedOut)
        #expect(try fixture.store.read() == nil)
    }

    @Test func observedSignedOutStatePreservesCurrentErrorAndResetDraft() async {
        let fixture = Fixture()
        await fixture.workflow.setSignInFailure(.invalidCredentials)
        fixture.fillSignIn()
        _ = await fixture.model.signIn()
        let observed = await fixture.model.synchronizeSession()
        #expect(observed == .signedOut)
        #expect(fixture.model.failure == .invalidCredentials)
        fixture.model.openPasswordReset()
        fixture.model.email = "sample-reset" + "@example.invalid"
        _ = await fixture.model.synchronizeSession()
        #expect(fixture.model.step == .passwordReset)
        #expect(fixture.model.email == "sample-reset" + "@example.invalid")
    }

    @Test func observedValidationAndSignOutResynchronizeStaleAuthPresentation() async throws {
        let fixture = Fixture()
        let attempt = try await fixture.session.beginAuthentication()
        let validating = await fixture.model.synchronizeSession()
        #expect(validating == .validating)
        #expect(fixture.model.step == .validating)
        await fixture.session.cancelAuthentication(attempt)
        let signedOut = await fixture.model.synchronizeSession()
        #expect(signedOut == .signedOut)
        #expect(fixture.model.step == .signIn)
    }

    @Test func contractValidationPreservesExistingPasswordAndAsciiDigits() {
        let address = "employee+" + "tag@" + "example.invalid"
        #expect(AuthInputValidation.email(" " + address + " ") == address)
        #expect(AuthInputValidation.passwordIssue("x") == nil)
        #expect(AuthInputValidation.passwordIssue("") == .passwordRequired)
        #expect(AuthInputValidation.passwordIssue(String(repeating: "x", count: 1025)) == .passwordTooLong)
        #expect(AuthInputValidation.codeIsValid("000001"))
        #expect(!AuthInputValidation.codeIsValid("١٢٣٤٥٦"))
        #expect(!AuthInputValidation.codeIsValid("12 345"))
    }
}

private enum FixtureValues {
    static let userID = "11111111-1111-4111-8111-111111111111"
    static let organizationID = "22222222-2222-4222-8222-222222222222"
    static let factorID = "verified-factor"
    static let initialAccess = "unit-initial-access"
    static let refresh = "unit-initial-refresh"
    static let verifiedAccess = "unit-verified-access"
    static let verifiedRefresh = "unit-verified-refresh"
}

@MainActor
private struct Fixture {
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

private final class TestRefreshStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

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

private struct FakeSessionTransport: SessionTransport {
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

private actor FakeAuthWorkflow: AuthWorkflowServing {
    private(set) var signInCount = 0
    private(set) var factorCount = 0
    private(set) var verifyCount = 0
    private(set) var resetCount = 0
    private var signInFailure: AuthWorkflowFailure?
    private var verifyFailure: AuthWorkflowFailure?
    private var availableFactors = [AuthMFAFactor(id: FixtureValues.factorID, friendlyName: nil)]
    private var holdSignIn = false
    private var holdVerify = false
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

    func factors(challenge: SessionChallengeCredential) async throws -> [AuthMFAFactor] {
        factorCount += 1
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
