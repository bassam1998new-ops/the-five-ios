import CoreAuth
import CoreNetwork
@testable import FeatureAuth
import Foundation
import Testing

@MainActor
struct AuthFeatureModelTests {
    @Test func signInControlRequiresBothFieldsBeforeItEnables() {
        let fixture = Fixture()
        #expect(!fixture.model.canSignIn)
        fixture.model.email = "employee" + "@" + "example.invalid"
        #expect(!fixture.model.canSignIn)
        fixture.model.password = "x"
        #expect(fixture.model.canSignIn)
        fixture.model.password = ""
        #expect(!fixture.model.canSignIn)
    }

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

    @Test func failedLocalCleanupDoesNotPresentCompletedSignOut() async {
        let fixture = Fixture()
        fixture.fillSignIn()
        _ = await fixture.model.signIn()
        fixture.store.failClears(true)
        let failed = await fixture.model.signOut()
        #expect(failed == .unavailable)
        #expect(fixture.model.step == .sessionUnavailable)
        #expect(fixture.model.localCleanupUnavailable)
        fixture.store.failClears(false)
        let retried = await fixture.model.signOut()
        #expect(retried == .signedOut)
        #expect(fixture.model.step == .signIn)
        #expect(!fixture.model.localCleanupUnavailable)
    }

    @Test func actorSignOutDuringFactorFetchReconcilesAfterBusySignal() async {
        let fixture = Fixture(gate: .needsMFA)
        await fixture.workflow.suspendFactors()
        fixture.fillSignIn()
        let operation = Task { await fixture.model.signIn() }
        await fixture.workflow.waitForSuspendedFactors()
        _ = await fixture.session.signOut()
        _ = await fixture.model.synchronizeSession()
        await fixture.workflow.completeSuspendedFactors()
        _ = await operation.value
        #expect(fixture.model.step == .signIn)
        #expect(fixture.model.factors.isEmpty)
        #expect(!fixture.model.isBusy)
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
