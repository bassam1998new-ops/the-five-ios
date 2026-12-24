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
    case sessionUnavailable
    case authorized
}

public enum AuthFieldIssue: String, Equatable, Sendable {
    case emailInvalid = "auth.emailInvalid"
    case passwordRequired = "auth.passwordRequired"
    case passwordTooLong = "auth.passwordTooLong"
}

/// Validates input against the pinned mobile auth contract without imposing a sign-up password policy.
public enum AuthInputValidation {
    public static func email(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let localPart = #"^(?!\.)(?!.*\.\.)([A-Za-z0-9_'+\-\.]*)[A-Za-z0-9_+-]"#
        let domain = #"@([A-Za-z0-9][A-Za-z0-9\-]*\.)+[A-Za-z]{2,}$"#
        let expression = localPart + domain
        guard value.unicodeScalars.count <= 320,
              value.range(of: expression, options: .regularExpression) == value.startIndex ..< value.endIndex
        else {
            return nil
        }
        return value
    }

    public static func passwordIssue(_ input: String) -> AuthFieldIssue? {
        if input.isEmpty {
            .passwordRequired
        } else if input.unicodeScalars.count > 1024 {
            .passwordTooLong
        } else {
            nil
        }
    }

    public static func codeIsValid(_ code: String) -> Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy { (48 ... 57).contains($0) }
    }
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

    @ObservationIgnored private let session: AuthSession
    @ObservationIgnored private let workflow: any AuthWorkflowServing
    @ObservationIgnored private var operation: UUID?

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
            step = .signIn
            return await session.state()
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
        guard !isBusy else { return nil }
        // An app-level session observation must not clear a coherent form's error/reset draft.
        guard !represents(state) else { return state }
        guard let current = beginOperation() else { return nil }
        defer { finishOperation(current) }
        return await display(session.state(), operation: current)
    }

    public func retrySession() async -> SessionState? {
        guard step == .sessionUnavailable || step == .mfaUnavailable else {
            return nil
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
        await session.signOut()
        if operation == current {
            step = .signIn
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
        case .unavailable: step == .sessionUnavailable
        }
    }

    func display(_ state: SessionState, operation current: UUID) async -> SessionState? {
        guard isCurrent(current) else {
            return nil
        }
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
        }
    }

    func mapped(_ error: any Error) -> AuthWorkflowFailure {
        error as? AuthWorkflowFailure ?? .unavailable
    }
}
