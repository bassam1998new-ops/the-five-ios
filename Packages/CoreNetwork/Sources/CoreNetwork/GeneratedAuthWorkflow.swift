import CoreAuth
import Foundation
import OpenAPIRuntime

public struct AuthSignInReceipt: Sendable {
    public let tokens: SessionTokens
    public let userID: String

    public init(tokens: SessionTokens, userID: String) {
        self.tokens = tokens
        self.userID = userID
    }
}

public struct AuthMFAFactor: Equatable, Identifiable, Sendable {
    public let id: String
    public let friendlyName: String?

    public init(id: String, friendlyName: String?) {
        self.id = id
        self.friendlyName = friendlyName
    }
}

/// Closed, non-sensitive result categories; never forward a provider's raw message or request body.
public enum AuthWorkflowFailure: Error, Equatable, Sendable {
    case invalidCredentials
    case invalidCode
    case accessDenied
    case validation
    case rateLimited
    case updateRequired
    case unavailable
}

/// The terms text the person sees and accepts. The server refuses any other version.
public enum TermsOfService {
    public static let version = "2026-08-29"
}

public protocol AuthWorkflowServing: Sendable {
    func signIn(email: String, password: String) async throws -> AuthSignInReceipt
    func factors(challenge: SessionChallengeCredential) async throws -> [AuthMFAFactor]
    func verify(challenge: SessionChallengeCredential, factorID: String, code: String) async throws -> SessionTokens
    func requestPasswordReset(email: String) async throws
    func acceptTerms(challenge: SessionChallengeCredential) async throws
}

/// All requests are generated from the pinned OpenAPI snapshot.
/// The caller owns the auth attempt lease, the session actor owns credentials and validation.
public struct GeneratedAuthWorkflow: AuthWorkflowServing {
    private let network: NetworkClient
    private let serverURL: URL
    private let transport: any ClientTransport

    public init(network: NetworkClient, serverURL: URL) {
        self.init(network: network, serverURL: serverURL, transport: LiveTransport.shared)
    }

    init(network: NetworkClient, serverURL: URL, transport: any ClientTransport) {
        self.network = network
        self.serverURL = serverURL
        self.transport = transport
    }

    public func signIn(email: String, password: String) async throws -> AuthSignInReceipt {
        try await safe {
            let output = try await client().authSignIn(.init(body: .json(.init(email: email, password: password))))
            switch output {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok, !payload.data.userId.isEmpty else {
                    throw AuthWorkflowFailure.unavailable
                }
                let data = payload.data
                return AuthSignInReceipt(
                    tokens: SessionTokens(
                        accessToken: data.accessToken,
                        refreshToken: data.refreshToken,
                        expiresIn: data.expiresIn
                    ),
                    userID: data.userId
                )
            case .badRequest: throw AuthWorkflowFailure.validation
            case let .unauthorized(response):
                let code = try response.body.json.error.code
                if code == "mfa_required" || code == "terms_required" {
                    // A gate without an issued token is not a usable challenge.
                    throw AuthWorkflowFailure.accessDenied
                }
                throw AuthWorkflowFailure.invalidCredentials
            case .upgradeRequired: throw AuthWorkflowFailure.updateRequired
            case .tooManyRequests: throw AuthWorkflowFailure.rateLimited
            default: throw AuthWorkflowFailure.unavailable
            }
        }
    }

    public func factors(challenge: SessionChallengeCredential) async throws -> [AuthMFAFactor] {
        try await safe {
            let output = try await client(accessToken: challenge.accessToken).listMfaFactors(.init())
            switch output {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok else {
                    throw AuthWorkflowFailure.unavailable
                }
                var seen = Set<String>()
                return payload.data.factors.compactMap { factor in
                    guard factor.factorType == "totp", factor.status == "verified",
                          !factor.id.isEmpty, factor.id.count <= 256, seen.insert(factor.id).inserted
                    else {
                        return nil
                    }
                    return AuthMFAFactor(id: factor.id, friendlyName: factor.friendlyName)
                }
            case .unauthorized: throw AuthWorkflowFailure.accessDenied
            case .tooManyRequests: throw AuthWorkflowFailure.rateLimited
            default: throw AuthWorkflowFailure.unavailable
            }
        }
    }

    public func verify(
        challenge: SessionChallengeCredential,
        factorID: String,
        code: String
    ) async throws -> SessionTokens {
        try await safe {
            let output = try await client(accessToken: challenge.accessToken)
                .verifyMfaFactor(.init(body: .json(.init(factorId: factorID, code: code))))
            switch output {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok else {
                    throw AuthWorkflowFailure.unavailable
                }
                let data = payload.data
                return SessionTokens(
                    accessToken: data.accessToken,
                    refreshToken: data.refreshToken,
                    expiresIn: data.expiresIn
                )
            case .badRequest: throw AuthWorkflowFailure.validation
            case .unauthorized: throw AuthWorkflowFailure.invalidCode
            case .tooManyRequests: throw AuthWorkflowFailure.rateLimited
            default: throw AuthWorkflowFailure.unavailable
            }
        }
    }

    public func requestPasswordReset(email: String) async throws {
        try await safe {
            let output = try await client().authPasswordReset(.init(body: .json(.init(email: email))))
            switch output {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok, payload.data.sent else {
                    throw AuthWorkflowFailure.unavailable
                }
            case .badRequest: throw AuthWorkflowFailure.validation
            case .tooManyRequests: throw AuthWorkflowFailure.rateLimited
            default: throw AuthWorkflowFailure.unavailable
            }
        }
    }

    public func acceptTerms(challenge: SessionChallengeCredential) async throws {
        try await safe {
            let output = try await client(accessToken: challenge.accessToken)
                .acceptTerms(.init(body: .json(.init(version: TermsOfService.version))))
            switch output {
            case let .ok(response):
                guard try response.body.json.ok else { throw AuthWorkflowFailure.unavailable }
            case .badRequest: throw AuthWorkflowFailure.updateRequired
            case .unauthorized, .forbidden: throw AuthWorkflowFailure.accessDenied
            case .upgradeRequired: throw AuthWorkflowFailure.updateRequired
            case .tooManyRequests: throw AuthWorkflowFailure.rateLimited
            default: throw AuthWorkflowFailure.unavailable
            }
        }
    }

    private func client(accessToken: String? = nil) -> Client {
        network.generatedClient(serverURL: serverURL, accessToken: accessToken, transport: transport)
    }

    private func safe<T: Sendable>(_ action: () async throws -> T) async throws -> T {
        do {
            return try await action()
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as AuthWorkflowFailure {
            throw failure
        } catch {
            throw AuthWorkflowFailure.unavailable
        }
    }
}
