import CoreAuth
import CoreNetwork
import Foundation
import Observation

public enum AuthFeatureStep: Equatable, Sendable {
    case signIn
    case passwordReset
    case resetConfirmation
    case validating
    case mfa
    case mfaUnavailable
    case termsRequired
    case refused(SessionRefusal)
    case sessionUnavailable
    case authorized
}

@MainActor
@Observable
public final class AuthFeatureModel {
    public var email = ""
    public var password = ""
    public var code = ""
    public var selectedFactorID: String?

    public private(set) var step: AuthFeatureStep = .signIn
    public private(set) var isBusy = false
    public private(set) var emailIssue: AuthFieldIssue?
    public private(set) var passwordIssue: AuthFieldIssue?
    public private(set) var failure: AuthWorkflowFailure?
    public private(set) var factors: [AuthMFAFactor] = []
    public private(set) var localCleanupUnavailable = false

    @ObservationIgnored private let session: AuthSession
    @ObservationIgnored private let workflow: any AuthWorkflowServing
    @ObservationIgnored private var operation: UUID?
    @ObservationIgnored private var pendingSessionSync = false

    public init(session: AuthSession, workflow: any AuthWorkflowServing) {
        self.session = session
        self.workflow = workflow
    }

    public var canSignIn: Bool {
        !isBusy && !email.isEmpty && !password.isEmpty
    }

    public var canSendReset: Bool {
        !isBusy && !email.isEmpty
    }

    public var canVerify: Bool {
        guard let selectedFactorID else {
            return false
        }
        return !isBusy && AuthInputValidation.codeIsValid(code) && factors.contains { $0.id == selectedFactorID }
    }

    public func validateEmail() {
        emailIssue = AuthInputValidation.email(email) == nil ? .emailInvalid : nil
    }

    public func emailEdited() {
        if emailIssue != nil {
            validateEmail()
        }
        failure = nil
    }

    public func passwordEdited() {
        passwordIssue = nil
        failure = nil
    }

    public func codeEdited() {
        failure = nil
    }

    public func clearSensitiveInput() {
        password = ""
        code = ""
    }

    public func signIn() async -> SessionState? {
        guard step == .signIn, !isBusy else {
            return nil
        }
        validateEmail()
        passwordIssue = AuthInputValidation.passwordIssue(password)
        guard let address = AuthInputValidation.email(email), passwordIssue == nil,
              let current = beginOperation()
        else {
            return nil
        }
        let suppliedPassword = password
        defer {
            finishOperation(current)
        }

        var attempt: AuthAttempt?
        do {
            let lease = try await session.beginAuthentication()
            attempt = lease
            guard isCurrent(current) else {
                await session.cancelAuthentication(lease)
                return nil
            }
            let receipt = try await workflow.signIn(email: address, password: suppliedPassword)
            guard isCurrent(current) else {
                await session.cancelAuthentication(lease)
                return nil
            }
            password = ""
            let state = try await session.establish(receipt.tokens, expectedUserID: receipt.userID, attempt: lease)
            return await display(state, operation: current)
        } catch {
            if let attempt {
                await session.cancelAuthentication(attempt)
            }
            guard isCurrent(current) else {
                return nil
            }
            password = ""
            failure = mapped(error)
            return await display(session.state(), operation: current)
        }
    }

    public func verify() async -> SessionState? {
        guard step == .mfa, canVerify, let selectedFactorID, let current = beginOperation() else {
            return nil
        }
        let submittedCode = code
        defer {
            finishOperation(current)
        }
        guard await session.state() == .needsMFA,
              let challenge = await session.challengeCredential(),
              await session.isCurrent(challenge.attempt), isCurrent(current)
        else {
            return await display(session.state(), operation: current)
        }
        do {
            let tokens = try await workflow.verify(
                challenge: challenge,
                factorID: selectedFactorID,
                code: submittedCode
            )
            guard await session.isCurrent(challenge.attempt), isCurrent(current) else {
                return await display(session.state(), operation: current)
            }
            code = ""
            let state = try await session.establish(
                tokens,
                expectedUserID: challenge.expectedUserID,
                attempt: challenge.attempt
            )
            return await display(state, operation: current)
        } catch {
            guard await session.isCurrent(challenge.attempt), isCurrent(current) else {
                return await display(session.state(), operation: current)
            }
            code = ""
            failure = mapped(error)
            return await session.state()
        }
    }

    public func synchronizeSession() async -> SessionState? {
        let state = await session.state()
        guard !isBusy else {
            pendingSessionSync = true
            return nil
        }
        // An app-level session observation must not clear a coherent form's error/reset draft.
        guard !represents(state) else { return state }
        guard let current = beginOperation() else { return nil }
        defer { finishOperation(current) }
        return await display(session.state(), operation: current)
    }

    public func retrySession() async -> SessionState? {
        switch step {
        case .sessionUnavailable, .mfaUnavailable, .refused: break
        default: return nil
        }
        guard let current = beginOperation() else {
            return nil
        }
        defer {
            finishOperation(current)
        }
        let state = await session.revalidate()
        return await display(state, operation: current)
    }

    /// Records that the person accepts the terms on screen, then asks the server again.
    public func acceptTerms() async -> SessionState? {
        guard step == .termsRequired, let current = beginOperation() else { return nil }
        defer { finishOperation(current) }
        guard await session.state() == .needsTerms, let challenge = await session.challengeCredential(),
              isCurrent(current)
        else { return await display(session.state(), operation: current) }
        do {
            try await workflow.acceptTerms(challenge: challenge)
        } catch {
            guard isCurrent(current) else { return nil }
            failure = mapped(error)
            return await session.state()
        }
        guard await session.isCurrent(challenge.attempt), isCurrent(current) else {
            return await display(session.state(), operation: current)
        }
        return await display(session.revalidate(attempt: challenge.attempt), operation: current)
    }

    public func openPasswordReset() {
        guard step == .signIn, !isBusy else {
            return
        }
        clearSensitiveInput()
        failure = nil
        emailIssue = nil
        step = .passwordReset
    }

    public func backFromReset() {
        guard !isBusy, step == .passwordReset || step == .resetConfirmation else {
            return
        }
        failure = nil
        emailIssue = nil
        step = .signIn
    }

    public func requestPasswordReset() async {
        guard step == .passwordReset, !isBusy else {
            return
        }
        validateEmail()
        guard let address = AuthInputValidation.email(email), let current = beginOperation() else {
            return
        }
        defer {
            finishOperation(current)
        }
        do {
            try await workflow.requestPasswordReset(email: address)
            guard isCurrent(current) else {
                return
            }
            step = .resetConfirmation
        } catch {
            guard isCurrent(current) else {
                return
            }
            failure = mapped(error)
        }
    }

    /// Cancels the attempt in the shared session owner before any late network result can establish an account.
    public func signOut(clearEmail: Bool = true) async -> SessionState {
        let current = UUID()
        operation = current
        isBusy = true
        clearSensitiveInput()
        if clearEmail {
            email = ""
        }
        factors = []
        selectedFactorID = nil
        failure = nil
        emailIssue = nil
        passwordIssue = nil
        step = .validating
        let state = await session.signOut()
        if operation == current {
            _ = await display(state, operation: current)
        }
        finishOperation(current)
        return await session.state()
    }
}

private extension AuthFeatureModel {
    func represents(_ state: SessionState) -> Bool {
        switch state {
        case .signedOut: [.signIn, .passwordReset, .resetConfirmation].contains(step)
        case .validating: step == .validating
        case .authorized: step == .authorized
        case .needsMFA: [.mfa, .mfaUnavailable].contains(step)
        case .needsTerms: step == .termsRequired
        case let .refused(reason): step == .refused(reason)
        case .unavailable: step == .sessionUnavailable
        }
    }

    func display(_ state: SessionState, operation current: UUID) async -> SessionState? {
        guard isCurrent(current) else {
            return nil
        }
        let cleanup = await session.requiresLocalCleanup()
        guard isCurrent(current) else { return nil }
        localCleanupUnavailable = cleanup
        switch state {
        case .signedOut:
            clearSensitiveInput()
            step = .signIn
            factors = []
            selectedFactorID = nil
        case .validating:
            step = .validating
        case .authorized:
            clearSensitiveInput()
            factors = []
            selectedFactorID = nil
            step = .authorized
        case .needsMFA:
            await loadFactors(operation: current)
        case .needsTerms:
            clearSensitiveInput()
            step = .termsRequired
        case let .refused(reason):
            clearSensitiveInput()
            step = .refused(reason)
        case .unavailable:
            clearSensitiveInput()
            step = .sessionUnavailable
        }
        let latest = await session.state()
        guard isCurrent(current) else {
            return nil
        }
        if latest != state {
            return await display(latest, operation: current)
        }
        return latest
    }

    func loadFactors(operation current: UUID) async {
        step = .mfaUnavailable
        code = ""
        factors = []
        selectedFactorID = nil
        guard await session.state() == .needsMFA,
              let challenge = await session.challengeCredential(),
              await session.isCurrent(challenge.attempt), isCurrent(current)
        else {
            return
        }
        do {
            let available = try await workflow.factors(challenge: challenge)
            guard await session.isCurrent(challenge.attempt), isCurrent(current) else {
                return
            }
            factors = available
            selectedFactorID = available.first?.id
            step = available.isEmpty ? .mfaUnavailable : .mfa
        } catch {
            guard await session.isCurrent(challenge.attempt), isCurrent(current) else {
                return
            }
            failure = mapped(error)
        }
    }

    func beginOperation() -> UUID? {
        guard !isBusy else {
            return nil
        }
        let current = UUID()
        operation = current
        isBusy = true
        failure = nil
        return current
    }

    func isCurrent(_ current: UUID) -> Bool {
        operation == current && !Task.isCancelled
    }

    func finishOperation(_ current: UUID) {
        if operation == current {
            operation = nil
            isBusy = false
            if pendingSessionSync {
                pendingSessionSync = false
                Task { _ = await synchronizeSession() }
            }
        }
    }

    func mapped(_ error: any Error) -> AuthWorkflowFailure {
        error as? AuthWorkflowFailure ?? .unavailable
    }
}
