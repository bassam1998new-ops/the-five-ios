import Foundation

// Keep credential/generation mutation private to one source file.
// swiftlint:disable file_length

/// The single owner of identity, access credentials, refresh rotation and session generations.
public actor AuthSession: SessionAuthorizationProviding {
    private struct Candidate {
        let tokens: SessionTokens
        let expiresAt: Date
        let revision = UUID()
        var rejected = false
    }

    private struct RenewalFlight {
        let epoch: UUID
        let id: UUID
        let task: Task<SessionState, any Error>
    }

    private let store: any RefreshCredentialStore
    private let transport: any SessionTransport
    private let now: @Sendable () -> Date
    private var stateObservers: [UUID: AsyncStream<SessionState>.Continuation] = [:]
    private var currentState = SessionState.signedOut {
        didSet {
            guard oldValue != currentState else { return }
            for observer in stateObservers.values {
                observer.yield(currentState)
            }
        }
    }

    private var generation = UUID()
    private var candidate: Candidate?
    private var access: SessionCredential?
    private var expectedUserID: String?
    private var expectedContext: SessionContext?
    private var persistedRefresh: String?
    private var restoreBlocked = false
    private var retryAfter: Date?
    private var retryError = SessionError.unavailable
    private var renewal: RenewalFlight?
    private var validationEpoch: UUID?
    private var transitionAttempt: AuthAttempt?
    /// Kept while the same account is refused for a suspended workspace.
    private var suspendedLease: SuspendedAccountLease?

    /// Compatibility scaffold. It is explicitly unconfigured and cannot authenticate.
    public init() {
        store = DisabledRefreshCredentialStore()
        transport = UnavailableSessionTransport()
        now = { Date() }
    }

    public init(
        store: any RefreshCredentialStore,
        transport: any SessionTransport,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.transport = transport
        self.now = now
    }

    public func requiresLocalCleanup() -> Bool {
        restoreBlocked
    }

    public func state() -> SessionState {
        currentState
    }

    /// A current snapshot and lossless state changes, including network-triggered revocation.
    /// Keep one observer in the app coordinator; apply scope changes and clear protected data together.
    public func stateChanges() -> AsyncStream<SessionState> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<SessionState>.makeStream()
        stateObservers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeStateObserver(id) }
        }
        continuation.yield(currentState)
        return stream
    }

    private func removeStateObserver(_ id: UUID) {
        stateObservers[id] = nil
    }

    public func isSignedIn() -> Bool {
        if case .authorized = currentState {
            return true
        }
        return false
    }

    /// Explicitly starting a different authentication attempt retires the old account first.
    public func beginAuthentication() throws -> AuthAttempt {
        invalidate()
        try clearStored()
        currentState = .validating
        let attempt = AuthAttempt(generation: generation)
        transitionAttempt = attempt
        return attempt
    }

    public func isCurrent(_ attempt: AuthAttempt) -> Bool {
        guard attempt.generation == generation else { return false }
        return switch currentState {
        case .validating, .needsMFA, .needsTerms, .refused, .unavailable: true
        case .signedOut, .authorized: false
        }
    }

    public func cancelAuthentication(_ attempt: AuthAttempt) {
        guard isCurrent(attempt) || transitionAttempt == attempt else { return }
        invalidate()
        try? clearStored()
    }

    /// Present an attempt after every awaited sign-in/MFA operation to prevent resurrection.
    @discardableResult
    public func establish(
        _ tokens: SessionTokens,
        expectedUserID: String? = nil,
        attempt: AuthAttempt? = nil
    ) async throws -> SessionState {
        guard let acceptedAttempt = attempt, isCurrent(acceptedAttempt) else {
            throw SessionError.staleSession
        }
        if let expectedUserID, let existing = self.expectedUserID, expectedUserID != existing {
            retireScope()
            throw SessionError.forbidden
        }
        transitionAttempt = acceptedAttempt
        defer {
            if transitionAttempt == acceptedAttempt {
                transitionAttempt = nil
            }
        }
        guard tokens.isValid else {
            retireScope()
            throw SessionError.invalidResponse
        }
        let expected = expectedUserID ?? self.expectedUserID
        // Consume the attempt before suspension, including challenge token replacement.
        generation = UUID()
        access = nil
        self.expectedUserID = expected
        currentState = .validating
        retryAfter = nil
        setCandidate(tokens)
        let epoch = generation
        defer {
            if Task.isCancelled, generation == epoch {
                retireScope()
            }
        }
        return try await validateCandidate(epoch: epoch)
    }

    public func challengeCredential() -> SessionChallengeCredential? {
        guard currentState == .needsMFA || currentState == .needsTerms,
              let candidate, candidate.expiresAt > now(), !candidate.rejected
        else { return nil }
        return SessionChallengeCredential(
            accessToken: candidate.tokens.accessToken,
            attempt: AuthAttempt(generation: generation),
            expectedUserID: expectedUserID
        )
    }

    public func challengeAccessToken() -> String? {
        challengeCredential()?.accessToken
    }

    @discardableResult
    public func signOut() async -> SessionState {
        let retired = candidate
        // A rotation already in flight ends its own server session when it finds itself retired.
        let refreshToken = renewal == nil ? retired?.tokens.refreshToken ?? persistedRefresh : nil
        let usable = retired.map { $0.expiresAt > now() && !$0.rejected } ?? false
        invalidate()
        try? clearStored()
        // Local data/access are already retired even if the service is offline.
        if usable, let retired {
            try? await transport.signOut(accessToken: retired.tokens.accessToken)
        } else if let refreshToken, let renewed = try? await transport.refresh(refreshToken: refreshToken) {
            // The server only ends a session for a live access token.
            try? await transport.signOut(accessToken: renewed.accessToken)
        }
        return currentState
    }

    @discardableResult
    public func restore() async -> SessionState {
        if isSignedIn() || challengeCredential() != nil {
            return currentState
        }
        if let flight = renewal, flight.epoch == generation {
            _ = try? await flight.task.value
            return currentState
        }
        if validationEpoch == generation || transitionAttempt != nil {
            return currentState
        }
        guard !restoreBlocked, mayRetry else { return currentState }
        if candidate != nil {
            return await revalidate()
        }

        let epoch = UUID()
        generation = epoch
        currentState = .validating
        do {
            guard let stored = try store.read(), !stored.isEmpty else {
                currentState = .signedOut
                return currentState
            }
            guard stored != LocalSessionRetirement.marker else {
                restoreBlocked = true
                currentState = .unavailable
                return currentState
            }
            persistedRefresh = stored
            _ = try await renew(refreshToken: stored)
        } catch {
            if generation == epoch, currentState == .validating {
                retireScope()
            }
        }
        return currentState
    }

    /// Foreground/permission revalidation cannot grant a different locally selected organization.
    @discardableResult
    public func revalidate(attempt: AuthAttempt? = nil) async -> SessionState {
        if let attempt, !isCurrent(attempt) {
            return currentState
        }
        if let flight = renewal, flight.epoch == generation {
            _ = try? await flight.task.value
            return currentState
        }
        if validationEpoch == generation || transitionAttempt != nil {
            return currentState
        }
        guard mayRetry, !restoreBlocked else { return currentState }
        guard let candidate else { return await restore() }

        let epoch = UUID()
        generation = epoch
        access = nil
        currentState = .validating
        do {
            if candidate.expiresAt <= now() || candidate.rejected {
                _ = try await renew(refreshToken: candidate.tokens.refreshToken)
            } else {
                _ = try await validateCandidate(epoch: epoch)
            }
        } catch {
            if generation == epoch, currentState == .validating {
                retireScope()
            }
        }
        return currentState
    }
}

public extension AuthSession {
    func owns(_ scope: SessionScope) async -> Bool {
        holds(scope)
    }

    private func holds(_ scope: SessionScope) -> Bool {
        currentState == .authorized(scope)
    }

    /// The permission record that came with the published scope, never one for another scope.
    func authority(for scope: SessionScope) -> SessionAuthority? {
        holds(scope) ? expectedContext?.authority : nil
    }

    /// Asks the server again without taking the screen away. True only when the same account came
    /// back with the same permissions. Any other answer retires the scope. No answer changes
    /// nothing and returns false: the caller keeps its own limit on how long that is acceptable.
    @discardableResult
    func reconfirm() async -> Bool {
        guard case let .authorized(scope) = currentState, let known = expectedContext else {
            await revalidate()
            return isSignedIn()
        }
        let failure: any Error
        do {
            let credential = try await authorizedCredential(for: scope)
            let context = try await transport.session(accessToken: credential.accessToken)
            guard holds(scope), !Task.isCancelled else { return false }
            if context == known {
                return true
            }
            failure = SessionError.staleSession
        } catch {
            guard holds(scope), !Task.isCancelled else { return false }
            failure = error
        }
        let read = failure as? SessionTransportFailure
        let rotation = failure as? SessionError
        if read == .unavailable || read == .rateLimited || rotation == .unavailable || rotation == .rateLimited {
            return false
        }
        await revalidate()
        return false
    }

    func isCurrent(_ scope: SessionScope) -> Bool {
        guard case let .authorized(currentScope) = currentState, let access else { return false }
        return currentScope == scope && access.scope == scope && freshAccess
    }

    func prepareRead(for scope: SessionScope) async -> Bool {
        do {
            _ = try await authorizedCredential(for: scope)
            return isCurrent(scope) && !Task.isCancelled
        } catch {
            return false
        }
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        try requireScope(scope)
        if let flight = renewal, flight.epoch == generation {
            _ = try await flight.task.value
        } else if !freshAccess {
            try await renewForCurrentScope()
        }
        return try checkedCredential(scope)
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        try requireScope(rejected.scope)
        if let flight = renewal, flight.epoch == generation {
            _ = try await flight.task.value
        } else if access?.revision == rejected.revision || !freshAccess {
            if access?.revision == rejected.revision {
                candidate?.rejected = true
            }
            try await renewForCurrentScope()
        }
        // A late 401 from the preceding token uses the already rotated credential.
        return try checkedCredential(rejected.scope)
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        guard let access, access.scope == rejected.scope, access.revision == rejected.revision else { return }
        candidate?.rejected = true
        retireScope()
        retryAfter = now().addingTimeInterval(5)
    }

    private func renewForCurrentScope() async throws {
        guard let refreshToken = candidate?.tokens.refreshToken ?? persistedRefresh else {
            throw SessionError.signedOut
        }
        _ = try await renew(refreshToken: refreshToken)
    }

    private func requireScope(_ scope: SessionScope) throws {
        guard case let .authorized(current) = currentState else { throw stateError }
        guard current == scope else { throw SessionError.staleSession }
    }

    private func checkedCredential(_ scope: SessionScope) throws -> SessionCredential {
        try requireScope(scope)
        guard let access, access.scope == scope, freshAccess else { throw SessionError.staleSession }
        return access
    }

    private var freshAccess: Bool {
        guard let candidate, let access else { return false }
        return candidate.revision == access.revision && candidate.expiresAt > now() && !candidate.rejected
    }

    private var stateError: SessionError {
        switch currentState {
        case .signedOut: .signedOut
        case .needsMFA: .needsMFA
        case .needsTerms: .needsTerms
        case .refused: .forbidden
        case .unavailable: .unavailable
        case .validating, .authorized: .staleSession
        }
    }
}

extension AuthSession: SuspendedAccountAuthorizing {
    /// Nil unless the server just refused this account for a suspended workspace.
    public func suspendedAccount() -> SuspendedAccountLease? {
        currentState == .refused(.workspaceSuspended) ? suspendedLease : nil
    }

    public func holds(_ lease: SuspendedAccountLease) -> Bool {
        suspendedLease == lease
    }

    /// Renewing here never asks for the session and never publishes a workspace.
    public func deletionCredential(for lease: SuspendedAccountLease) async throws -> SuspendedDeletionCredential {
        try requireSuspended(lease)
        if let flight = renewal, flight.epoch == generation {
            _ = try await flight.task.value
        } else if !usableCandidate {
            try await renewSuspended()
        }
        return try checkedDeletionCredential(lease)
    }

    public func refreshDeletionCredential(
        after rejected: SuspendedDeletionCredential
    ) async throws -> SuspendedDeletionCredential {
        try requireSuspended(rejected.lease)
        if let flight = renewal, flight.epoch == generation {
            _ = try await flight.task.value
        } else if candidate?.revision == rejected.revision || !usableCandidate {
            if candidate?.revision == rejected.revision {
                candidate?.rejected = true
            }
            try await renewSuspended()
        }
        return try checkedDeletionCredential(rejected.lease)
    }

    private var usableCandidate: Bool {
        candidate.map { $0.expiresAt > now() && !$0.rejected } ?? false
    }

    private func requireSuspended(_ lease: SuspendedAccountLease) throws {
        guard suspendedLease == lease else { throw SessionError.staleSession }
        guard currentState == .refused(.workspaceSuspended) else { throw SessionError.unavailable }
    }

    private func renewSuspended() async throws {
        guard let refreshToken = candidate?.tokens.refreshToken ?? persistedRefresh else {
            throw SessionError.signedOut
        }
        _ = try await renew(refreshToken: refreshToken, validating: false)
    }

    private func checkedDeletionCredential(
        _ lease: SuspendedAccountLease
    ) throws -> SuspendedDeletionCredential {
        try requireSuspended(lease)
        guard let candidate, usableCandidate else { throw SessionError.unavailable }
        return SuspendedDeletionCredential(
            lease: lease, accessToken: candidate.tokens.accessToken, revision: candidate.revision
        )
    }

    private func refuse(_ reason: SessionRefusal) {
        retireScope()
        currentState = .refused(reason)
        suspendedLease = reason == .workspaceSuspended
            ? suspendedLease ?? SuspendedAccountLease(id: UUID()) : nil
    }
}

extension AuthSession {
    private var mayRetry: Bool {
        retryAfter.map { now() >= $0 } ?? true
    }

    private func renew(refreshToken: String, validating: Bool = true) async throws -> SessionState {
        if let flight = renewal, flight.epoch == generation {
            return try await flight.task.value
        }
        guard mayRetry else { throw retryError }
        let epoch = generation
        let id = UUID()
        let task = Task {
            try await self.performRenewal(
                refreshToken: refreshToken, epoch: epoch, id: id, validating: validating
            )
        }
        renewal = RenewalFlight(epoch: epoch, id: id, task: task)
        return try await task.value
    }

    private func performRenewal(
        refreshToken: String, epoch: UUID, id: UUID, validating: Bool
    ) async throws -> SessionState {
        defer {
            if renewal?.id == id {
                renewal = nil
            }
        }
        let tokens: SessionTokens
        do {
            tokens = try await transport.refresh(refreshToken: refreshToken)
        } catch {
            return try applyFailure(error, epoch: epoch, refreshing: true)
        }
        guard generation == epoch else {
            // The person signed out while this was on its way. Do not leave the new session open.
            try? await transport.signOut(accessToken: tokens.accessToken)
            throw SessionError.staleSession
        }
        try requireGeneration(epoch)
        guard tokens.isValid else {
            retireScope()
            throw SessionError.invalidResponse
        }
        // The old refresh token is spent now, so the new one is saved before anything can fail.
        // It belongs to the same session. Access is still published only after /session answers.
        do {
            try store.write(tokens.refreshToken)
            persistedRefresh = tokens.refreshToken
        } catch {
            retireScope()
            throw SessionError.storageUnavailable
        }
        setCandidate(tokens)
        guard validating else { return currentState }
        return try await validateCandidate(epoch: epoch)
    }

    private func validateCandidate(epoch: UUID) async throws -> SessionState {
        try requireGeneration(epoch)
        guard let candidate, candidate.expiresAt > now(), !candidate.rejected else {
            retireScope()
            throw SessionError.unavailable
        }
        validationEpoch = epoch
        defer {
            if validationEpoch == epoch {
                validationEpoch = nil
            }
        }
        let context: SessionContext
        do {
            context = try await transport.session(accessToken: candidate.tokens.accessToken)
        } catch {
            return try applyFailure(error, epoch: epoch, refreshing: false)
        }
        try requireGeneration(epoch)
        guard candidate.expiresAt > now(), self.candidate?.revision == candidate.revision,
              self.candidate?.rejected == false
        else {
            retireScope()
            throw SessionError.unavailable
        }
        guard context.hasIdentity else {
            retireScope()
            throw SessionError.invalidResponse
        }
        guard context.isActive else {
            refuse(.workspaceSuspended)
            throw SessionError.forbidden
        }
        guard expectedUserID.map({ $0 == context.userID }) ?? true,
              expectedContext.map({ $0.sameIdentity(as: context) }) ?? true
        else {
            // A different account answered. Neither saved credential may open it later.
            invalidate()
            try clearStored()
            throw SessionError.forbidden
        }
        return try publishValidatedCandidate(candidate, context: context)
    }

    private func publishValidatedCandidate(
        _ candidate: Candidate, context: SessionContext
    ) throws -> SessionState {
        do {
            if persistedRefresh != candidate.tokens.refreshToken {
                try store.write(candidate.tokens.refreshToken)
                persistedRefresh = candidate.tokens.refreshToken
            }
        } catch {
            retireScope()
            throw SessionError.storageUnavailable
        }
        guard candidate.expiresAt > now() else {
            retireScope()
            throw SessionError.unavailable
        }
        suspendedLease = nil
        // A token rotation normally keeps its scope. If the server changed the authority with the
        // same identity, retire the old scope before publishing the new credential and record.
        // The state observer must see a new generation; late operations using the old one fail.
        if case .authorized = currentState, expectedContext != context {
            generation = UUID()
        }
        expectedUserID = context.userID
        expectedContext = context
        let scope = context.scope(generation: generation)
        access = SessionCredential(
            scope: scope,
            accessToken: candidate.tokens.accessToken,
            revision: candidate.revision
        )
        retryAfter = nil
        currentState = .authorized(scope)
        return currentState
    }

    private func applyFailure(_ error: any Error, epoch: UUID, refreshing: Bool) throws -> SessionState {
        try requireGeneration(epoch)
        let failure = error as? SessionTransportFailure ?? .unavailable
        if keepsState(after: failure, refreshing: refreshing) {
            // No answer changes nothing. Only this request fails; the pages, their drafts and their
            // unfinished writes stay, and the shell limits how long unconfirmed access lasts.
            retryError = failure == .rateLimited ? .rateLimited : .unavailable
            retryAfter = now().addingTimeInterval(failure == .rateLimited ? 30 : 5)
            throw retryError
        }
        switch failure {
        case .invalidRefresh where refreshing:
            invalidate()
            try clearStored()
            throw SessionError.signedOut
        case .needsMFA, .needsTerms:
            guard !refreshing else {
                retireScope()
                throw SessionError.invalidResponse
            }
            generation = UUID()
            access = nil
            currentState = failure == .needsMFA ? .needsMFA : .needsTerms
            return currentState
        case .rateLimited:
            retireScope()
            retryError = .rateLimited
            retryAfter = now().addingTimeInterval(30)
            throw SessionError.rateLimited
        case let .refused(reason):
            refuse(reason)
            throw SessionError.forbidden
        case .forbidden:
            retireScope()
            retryAfter = now().addingTimeInterval(5)
            throw SessionError.forbidden
        case .invalidResponse:
            retireScope()
            retryAfter = now().addingTimeInterval(5)
            throw SessionError.invalidResponse
        default:
            if failure == .unauthenticated {
                candidate?.rejected = true
            }
            retireScope()
            retryAfter = now().addingTimeInterval(5)
            throw SessionError.unavailable
        }
    }

    /// Signed in, no answer changes nothing. Suspended, nothing but a dead refresh token does.
    private func keepsState(after failure: SessionTransportFailure, refreshing: Bool) -> Bool {
        switch currentState {
        case .authorized: failure == .unavailable || failure == .rateLimited
        case .refused(.workspaceSuspended): refreshing && failure != .invalidRefresh
        default: false
        }
    }

    private func requireGeneration(_ epoch: UUID) throws {
        guard generation == epoch, !Task.isCancelled else { throw SessionError.staleSession }
    }

    private func setCandidate(_ tokens: SessionTokens) {
        candidate = Candidate(tokens: tokens, expiresAt: now().addingTimeInterval(TimeInterval(tokens.expiresIn)))
    }

    /// Retire published authority without silently deleting a credential on a transient failure.
    private func retireScope() {
        generation = UUID()
        access = nil
        currentState = .unavailable
    }

    private func invalidate() {
        generation = UUID()
        // Never cancelled: a rotation on its way finds the new generation and ends its own session.
        renewal = nil
        validationEpoch = nil
        transitionAttempt = nil
        suspendedLease = nil
        candidate = nil
        access = nil
        expectedUserID = nil
        expectedContext = nil
        retryAfter = nil
        currentState = .signedOut
    }

    private func clearStored() throws {
        // Inhibit restoration durably before deletion where storage permits. Always try
        // deletion even if the marker write failed; if both fail no durable promise is made.
        try? store.write(LocalSessionRetirement.marker)
        persistedRefresh = nil
        do {
            try store.clear()
            restoreBlocked = false
        } catch {
            restoreBlocked = true
            currentState = .unavailable
            throw SessionError.storageUnavailable
        }
    }
}

// swiftlint:enable file_length
