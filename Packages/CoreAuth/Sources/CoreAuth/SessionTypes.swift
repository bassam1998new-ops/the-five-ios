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
    /// The server answered and refused this account. Trying again changes nothing by itself.
    case refused(SessionRefusal)
    case unavailable
}

/// Why the server does not open a workspace for a signed-in account.
public enum SessionRefusal: Sendable, Equatable {
    case workspaceSuspended
    case workspaceDenied
    case signupIncomplete
    case updateRequired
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

/// Names one signed-in account whose workspace is suspended. Only the session owner can make one, and
/// it stops working on sign-out, another account or a later successful sign-in.
public struct SuspendedAccountLease: Sendable, Equatable {
    let id: UUID
}

/// The access token of a suspended account, for deleting that account and nothing else. It carries
/// no scope, so no other request can be made with it.
public struct SuspendedDeletionCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let lease: SuspendedAccountLease
    public let accessToken: String
    let revision: UUID

    public var description: String {
        "SuspendedDeletionCredential(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public protocol SuspendedAccountAuthorizing: Sendable {
    func deletionCredential(for lease: SuspendedAccountLease) async throws -> SuspendedDeletionCredential
    func refreshDeletionCredential(
        after rejected: SuspendedDeletionCredential
    ) async throws -> SuspendedDeletionCredential
    func holds(_ lease: SuspendedAccountLease) async -> Bool
}

/// CoreNetwork consumes this narrow seam, with no dependency cycle.
public protocol SessionAuthorizationProviding: Sendable {
    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential
    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential
    func isCurrent(_ scope: SessionScope) async -> Bool
    /// The same account and generation still own the session, even if the access token just expired.
    /// An answer that already arrived belongs to this scope; a new request needs `authorizedCredential`.
    func owns(_ scope: SessionScope) async -> Bool
    func prepareRead(for scope: SessionScope) async -> Bool
    func rejectCredential(_ rejected: SessionCredential) async
}

public extension SessionAuthorizationProviding {
    func owns(_ scope: SessionScope) async -> Bool {
        await isCurrent(scope)
    }

    func prepareRead(for scope: SessionScope) async -> Bool {
        await isCurrent(scope)
    }
}

/// Identity comes from generated /session; its org_id is not a physical workplace header.
public struct SessionContext: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let userID: String
    public let sessionID: String
    public let organizationID: String
    public let personID: String
    public let isActive: Bool
    /// Nil when the server's permission record could not be read. That grants nothing.
    public let authority: SessionAuthority?

    public init(
        userID: String, sessionID: String, organizationID: String, personID: String, isActive: Bool,
        authority: SessionAuthority? = nil
    ) {
        self.userID = userID
        self.sessionID = sessionID
        self.organizationID = organizationID
        self.personID = personID
        self.isActive = isActive
        self.authority = authority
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
    case refused(SessionRefusal)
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
