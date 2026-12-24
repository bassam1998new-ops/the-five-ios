import Foundation

public enum EntitlementState: Equatable, Sendable {
    case signedOut
    case unavailable
    case loading
    case ready(EntitlementSession)
}

public struct EntitlementRefresh: Equatable, Hashable, Sendable {
    public let scope: EntitlementScope
    private let nonce: UUID

    fileprivate init(scope: EntitlementScope) {
        self.scope = scope
        nonce = UUID()
    }
}

/// All mutations are synchronous. The owner serializes them on the main actor;
/// async network completions must present the exact refresh ticket.
public struct EntitlementStore: Equatable, Sendable {
    public private(set) var scope: EntitlementScope?
    public private(set) var state: EntitlementState = .signedOut
    /// Changes on each accepted snapshot, even if its identity and grants compare equal.
    /// Any in-flight refresh or retired scope clears it.
    public private(set) var authorityRevision: UUID?
    private var pending: EntitlementRefresh?

    public init() {}

    public mutating func setScope(_ next: EntitlementScope?) {
        guard scope != next else {
            return
        }
        scope = next
        authorityRevision = nil
        pending = nil
        state = next == nil ? .signedOut : .unavailable
    }

    /// Hide access and drop in-flight authority when a scene leaves the foreground.
    public mutating func invalidate() {
        authorityRevision = nil
        pending = nil
        state = scope == nil ? .signedOut : .unavailable
    }

    /// Foreground, permission conflict and approved future update signals all use this path.
    /// Nothing from the old snapshot can authorize while fresh authority is unresolved.
    public mutating func beginRefresh() -> EntitlementRefresh? {
        guard let scope, scope.isValid else {
            return nil
        }
        let ticket = EntitlementRefresh(scope: scope)
        pending = ticket
        authorityRevision = nil
        state = .loading
        return ticket
    }

    /// False means stale, mismatched or invalid authority; access is never granted from it.
    @discardableResult
    public mutating func accept(
        _ snapshot: EntitlementSession,
        for ticket: EntitlementRefresh,
        at now: Date = .now
    ) -> Bool {
        guard pending == ticket, scope == ticket.scope else {
            return false
        }
        pending = nil
        guard snapshot.scope == ticket.scope, snapshot.isValid(at: now) else {
            state = .unavailable
            return false
        }
        authorityRevision = UUID()
        state = .ready(snapshot)
        return true
    }

    /// Only the active request may report unavailable. An older refusal cannot clear newer authority.
    @discardableResult
    public mutating func fail(for ticket: EntitlementRefresh) -> Bool {
        guard pending == ticket, scope == ticket.scope else {
            return false
        }
        pending = nil
        state = .unavailable
        return true
    }

    public func session(at now: Date = .now) -> EntitlementSession? {
        guard case let .ready(snapshot) = state, snapshot.scope == scope, snapshot.isValid(at: now) else {
            return nil
        }
        return snapshot
    }

    @discardableResult
    public mutating func expire(at now: Date = .now) -> Bool {
        guard case .ready = state, session(at: now) == nil else {
            return false
        }
        authorityRevision = nil
        state = .unavailable
        return true
    }
}
