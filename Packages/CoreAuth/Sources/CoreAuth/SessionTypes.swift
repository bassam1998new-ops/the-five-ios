import Foundation

public struct SessionScope: Sendable, Equatable, Hashable, CustomStringConvertible, CustomDebugStringConvertible {
    public let userID: String
    public let sessionID: String
    public let organizationID: String
    public let personID: String
    public let generation: UUID

    public init(userID: String, sessionID: String, organizationID: String, personID: String, generation: UUID) {
        self.userID = userID
        self.sessionID = sessionID
        self.organizationID = organizationID
        self.personID = personID
        self.generation = generation
    }

    public var description: String {
        "SessionScope(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public enum SessionState: Sendable, Equatable {
    case signedOut
    case validating
    case authorized(SessionScope)
    case needsMFA
    case needsTerms
    case unavailable
}

public enum SessionError: Error, Sendable, Equatable {
    case signedOut
    case staleSession
    case unavailable
    case rateLimited
    case forbidden
    case invalidResponse
    case storageUnavailable
    case needsMFA
    case needsTerms
}

/// Awaited sign-in/MFA responses may only commit under their original generation.
public struct AuthAttempt: Sendable, Equatable {
    let generation: UUID
}

public struct SessionTokens: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let accessToken: String
    public let refreshToken: String
    public let expiresIn: Int

    public init(accessToken: String, refreshToken: String, expiresIn: Int) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
    }

    public var description: String {
        "SessionTokens(redacted)"
    }

    public var debugDescription: String {
        description
    }

    var isValid: Bool {
        Self.validToken(accessToken) && Self.validToken(refreshToken)
            && refreshToken.count <= 4096 && expiresIn > 0 && expiresIn <= 9_007_199_254_740_991
    }

    private static func validToken(_ token: String) -> Bool {
        !token.isEmpty && !token.unicodeScalars.contains {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }
    }
}

/// A memory-only request lease. Scope alone is never an authorization grant.
public struct SessionCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let scope: SessionScope
    public let accessToken: String
    public let revision: UUID

    public init(scope: SessionScope, accessToken: String, revision: UUID) {
        self.scope = scope
        self.accessToken = accessToken
        self.revision = revision
    }

    public var description: String {
        "SessionCredential(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public struct SessionChallengeCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let accessToken: String
    public let attempt: AuthAttempt
    public let expectedUserID: String?

    public var description: String {
        "SessionChallengeCredential(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

/// CoreNetwork consumes this narrow seam, with no dependency cycle.
public protocol SessionAuthorizationProviding: Sendable {
    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential
    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential
    func isCurrent(_ scope: SessionScope) async -> Bool
    func prepareRead(for scope: SessionScope) async -> Bool
    func rejectCredential(_ rejected: SessionCredential) async
}

public extension SessionAuthorizationProviding {
    func prepareRead(for scope: SessionScope) async -> Bool {
        await isCurrent(scope)
    }

    func rejectCredential(_ rejected: SessionCredential) async {}
}

/// Identity comes from generated /session; its org_id is not a physical workplace header.
public struct SessionContext: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let userID: String
    public let sessionID: String
    public let organizationID: String
    public let personID: String
    public let isActive: Bool

    public init(userID: String, sessionID: String, organizationID: String, personID: String, isActive: Bool) {
        self.userID = userID
        self.sessionID = sessionID
        self.organizationID = organizationID
        self.personID = personID
        self.isActive = isActive
    }

    public var description: String {
        "SessionContext(redacted)"
    }

    public var debugDescription: String {
        description
    }

    var hasIdentity: Bool {
        [userID, sessionID, organizationID, personID].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func sameIdentity(as other: Self) -> Bool {
        userID == other.userID && sessionID == other.sessionID
            && organizationID == other.organizationID && personID == other.personID
    }

    func scope(generation: UUID) -> SessionScope {
        SessionScope(
            userID: userID, sessionID: sessionID, organizationID: organizationID,
            personID: personID, generation: generation
        )
    }
}

/// Invalid refresh is distinct from an expired/rejected access token.
public enum SessionTransportFailure: Error, Sendable, Equatable {
    case invalidRefresh
    case unauthenticated
    case needsMFA
    case needsTerms
    case forbidden
    case rateLimited
    case unavailable
    case invalidResponse
}

public protocol SessionTransport: Sendable {
    func refresh(refreshToken: String) async throws -> SessionTokens
    func session(accessToken: String) async throws -> SessionContext
    func signOut(accessToken: String) async throws
}

struct UnavailableSessionTransport: SessionTransport {
    func refresh(refreshToken: String) async throws -> SessionTokens {
        throw SessionTransportFailure.unavailable
    }

    func session(accessToken: String) async throws -> SessionContext {
        throw SessionTransportFailure.unavailable
    }

    func signOut(accessToken: String) async throws {
        throw SessionTransportFailure.unavailable
    }
}
