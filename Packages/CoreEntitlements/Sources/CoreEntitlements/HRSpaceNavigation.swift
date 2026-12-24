import CoreContracts
import Foundation

/// HR space navigation is a substate of the product shell, not an authority owner.
/// The caller always supplies the actual current EntitlementStore. No grants or rows are cached here.
public struct HRSpaceNavigation: Equatable, Sendable {
    private let policy: HRSpaceRoutingPolicy
    private var boundScope: EntitlementScope?
    private var boundRevision: UUID?
    private var selection: HRSpaceDestination?
    public private(set) var navigationEpoch = UUID()
    public private(set) var refusedDestination = false

    public init(policy: HRSpaceRoutingPolicy = .unverified) {
        self.policy = policy
    }

    public func availableSpaces(in store: EntitlementStore, at now: Date = .now) -> [HRSpace] {
        guard store.authorityRevision != nil, let session = store.session(at: now) else { return [] }
        return policy.permittedSpaces(in: session, at: now)
    }

    public func availableDestinations(
        in store: EntitlementStore,
        space: HRSpace,
        at now: Date = .now
    ) -> [HRSpaceDestination] {
        guard store.authorityRevision != nil, let session = store.session(at: now) else { return [] }
        return policy.permittedRoutes(for: space, in: session, at: now)
    }

    public func visibleDestination(in store: EntitlementStore, at now: Date = .now) -> HRSpaceDestination? {
        guard isBound(to: store, at: now), let selection,
              availableDestinations(in: store, space: selection.space, at: now).contains(selection)
        else { return nil }
        return selection
    }

    public func visibleSpace(in store: EntitlementStore, at now: Date = .now) -> HRSpace? {
        visibleDestination(in: store, at: now)?.space
    }

    public func canSwitchSpace(in store: EntitlementStore, at now: Date = .now) -> Bool {
        visibleDestination(in: store, at: now) != nil && availableSpaces(in: store, at: now).count > 1
    }

    /// Re-admit only from the latest accepted authority revision; never restore a stale selection.
    /// New sign-in, tenant, generation or authority revision clears the navigation epoch.
    @discardableResult
    public mutating func admit(from store: EntitlementStore, at now: Date = .now) -> Bool {
        guard let scope = store.scope, let revision = store.authorityRevision,
              store.session(at: now) != nil
        else {
            clear()
            return false
        }
        if boundScope == scope, boundRevision == revision {
            return visibleDestination(in: store, at: now) != nil
        }
        clear()
        boundScope = scope
        boundRevision = revision
        if let space = availableSpaces(in: store, at: now).first {
            selection = availableDestinations(in: store, space: space, at: now).first
        }
        return selection != nil
    }

    /// Space selection is explicit. It resets the route and the native navigation epoch.
    @discardableResult
    public mutating func select(space: HRSpace, in store: EntitlementStore, at now: Date = .now) -> Bool {
        guard isBound(to: store, at: now),
              let first = availableDestinations(in: store, space: space, at: now).first
        else { return refuse() }
        if visibleSpace(in: store, at: now) != space {
            selection = first
            navigationEpoch = UUID()
        }
        refusedDestination = false
        return true
    }

    /// A direct destination cannot silently switch spaces, even when both are eligible.
    /// Each accepted changed destination receives a new lease, including A -> B -> A.
    @discardableResult
    public mutating func open(
        _ destination: HRSpaceDestination,
        in store: EntitlementStore,
        at now: Date = .now
    ) -> Bool {
        guard visibleSpace(in: store, at: now) == destination.space,
              availableDestinations(in: store, space: destination.space, at: now).contains(destination)
        else { return refuse() }
        if selection != destination {
            selection = destination
            navigationEpoch = UUID()
        }
        refusedDestination = false
        return true
    }

    /// The own employee identifier is usable only for a permitted personal route in
    /// the currently selected Employee Space. Shared Home/Me do not invent an identity.
    public func ownEmployeeID(
        for destination: HRSpaceDestination,
        in store: EntitlementStore,
        at now: Date = .now
    ) -> UUID? {
        guard destination.requiresVerifiedEmployee,
              visibleSpace(in: store, at: now) == .employee,
              availableDestinations(in: store, space: .employee, at: now).contains(destination),
              let grant = store.session(at: now)?.hrSpaceGrant(for: .employee, at: now),
              case let .linked(employeeID) = grant.employeeIdentity
        else { return nil }
        return employeeID
    }

    /// This permits presentation only. A Home route, staff role, employee link or team access
    /// cannot establish the separately verified organization-wide pulse.
    public func hasVerifiedEmployeeOrganizationPulse(
        in store: EntitlementStore,
        at now: Date = .now
    ) -> Bool {
        guard visibleDestination(in: store, at: now) == .employee(.home),
              let grant = store.session(at: now)?.hrSpaceGrant(for: .employee, at: now)
        else { return false }
        return grant.organizationPulseAccess == .verifiedOrganization
    }

    /// Call in the same shell transaction that clears protected feature models and native paths.
    public mutating func clear() {
        boundScope = nil
        boundRevision = nil
        selection = nil
        refusedDestination = false
        navigationEpoch = UUID()
    }

    public mutating func refuseUnverifiedLink() {
        refusedDestination = true
    }

    public mutating func dismissRefusal() {
        refusedDestination = false
    }

    private func isBound(to store: EntitlementStore, at now: Date) -> Bool {
        guard let boundScope, let boundRevision, store.session(at: now) != nil else { return false }
        return store.scope == boundScope && store.authorityRevision == boundRevision
    }

    private mutating func refuse() -> Bool {
        refusedDestination = true
        return false
    }
}
