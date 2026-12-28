import CoreAuth
import CoreNetwork
import Observation

/// Emails the signed-in person a link to change their password. The address is never typed.
@MainActor
@Observable
final class PasswordLinkModel {
    enum Outcome: Equatable {
        case sent
        case tooMany
        /// No usable answer, so nobody knows whether the email went out.
        case noAnswer
        case updateRequired
        case refused

        var key: String {
            switch self {
            case .sent: "password.sent"
            case .tooMany: "password.tooMany"
            case .noAnswer: "password.noAnswer"
            case .updateRequired: "password.updateRequired"
            case .refused: "password.refused"
            }
        }
    }

    private(set) var email: String?
    private(set) var isSending = false
    private(set) var outcome: Outcome?

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void
    @ObservationIgnored private let request: (@MainActor (String) async throws -> Void)?

    init(
        api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void,
        request: (@MainActor (String) async throws -> Void)?
    ) {
        self.api = api
        self.scope = scope
        self.report = report
        self.request = request
    }

    /// No row without a way to send and a known address.
    var isOffered: Bool {
        request != nil && email != nil
    }

    /// The sign-in address wins; the record's address is only used when that answer is missing.
    func load(profileEmail: String?) async {
        guard request != nil else { return }
        switch await api.ownEmail(scope) {
        case let .success(value):
            email = value ?? profileEmail
        case let .failure(problem):
            email = email ?? profileEmail
            if problem.affectsAccount {
                report(problem)
            }
        }
    }

    func send() async {
        guard let request, let email, !isSending else { return }
        isSending = true
        outcome = nil
        defer { isSending = false }
        do {
            try await request(email)
            outcome = .sent
        } catch is CancellationError {
            outcome = .noAnswer
        } catch {
            switch error as? AuthWorkflowFailure {
            case .rateLimited: outcome = .tooMany
            case .updateRequired:
                outcome = .updateRequired
                report(APIProblem(.updateRequired))
            case .validation, .accessDenied, .invalidCredentials, .invalidCode: outcome = .refused
            case .unavailable, nil: outcome = .noAnswer
            }
        }
    }
}
