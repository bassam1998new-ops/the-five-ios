import CoreAuth
import CoreContracts
import CoreEntitlements
import FeatureHR
import Foundation
import Observation

/// Credential-free presentation lease. A feature still needs its own checked data/action grant.
struct HRSpaceFeatureContext: Equatable, Sendable {
    let scope: SessionScope
    let destination: HRSpaceDestination
    let authorityRevision: UUID
    let navigationEpoch: UUID
    let employeeIdentity: HREmployeeIdentity
    let ownEmployeeID: UUID?
    let verifiedOrganizationPulse: Bool
}

/// HR space substate uses the shell's current EntitlementStore; it never owns authority.
/// All space transitions retire scoped feature models before publishing a new context.
@MainActor
@Observable
final class HRSpaceComposition {
    private(set) var navigation: HRSpaceNavigation
    @ObservationIgnored private let employee: EmployeeReadModel
    @ObservationIgnored private let accessChanged: @MainActor (HRSpaceFeatureContext?) -> Void
    @ObservationIgnored private var readGrants: EmployeeReadGrants?

    init(
        policy: HRSpaceRoutingPolicy,
        employee: EmployeeReadModel,
        accessChanged: @escaping @MainActor (HRSpaceFeatureContext?) -> Void
    ) {
        navigation = HRSpaceNavigation(policy: policy)
        self.employee = employee
        self.accessChanged = accessChanged
    }

    func context(
        scope: SessionScope,
        store: EntitlementStore,
        destination requested: HRSpaceDestination? = nil
    ) -> HRSpaceFeatureContext? {
        guard store.scope == AppShellModel.entitlementScope(scope),
              let revision = store.authorityRevision,
              let destination = navigation.visibleDestination(in: store),
              requested == nil || requested == destination,
              let session = store.session()
        else { return nil }
        let identity: HREmployeeIdentity = destination.space == .employee
            ? session.hrSpaceGrant(for: .employee)?.employeeIdentity ?? .unknown
            : .unknown
        let employeeID = navigation.ownEmployeeID(for: destination, in: store)
        guard !destination.requiresVerifiedEmployee || employeeID != nil else { return nil }
        return HRSpaceFeatureContext(
            scope: scope, destination: destination, authorityRevision: revision,
            navigationEpoch: navigation.navigationEpoch, employeeIdentity: identity,
            ownEmployeeID: employeeID,
            verifiedOrganizationPulse: navigation.hasVerifiedEmployeeOrganizationPulse(in: store)
        )
    }

    func admit(scope: SessionScope, store: EntitlementStore, grants: EmployeeReadGrants) {
        guard store.scope == AppShellModel.entitlementScope(scope) else {
            clearAuthority()
            return
        }
        var updated = navigation
        guard updated.admit(from: store) else {
            clearAuthority()
            return
        }
        retireFeatureData()
        readGrants = grants
        navigation = updated
        publish(scope: scope, store: store)
    }

    @discardableResult
    func select(space: HRSpace, scope: SessionScope, store: EntitlementStore) -> Bool {
        guard context(scope: scope, store: store) != nil else { return false }
        var updated = navigation
        let accepted = updated.select(space: space, in: store)
        if accepted, updated.navigationEpoch != navigation.navigationEpoch {
            retireFeatureData()
        }
        navigation = updated
        if accepted {
            publish(scope: scope, store: store)
        }
        return accepted
    }

    @discardableResult
    func open(_ destination: HRSpaceDestination, scope: SessionScope, store: EntitlementStore) -> Bool {
        guard context(scope: scope, store: store) != nil else { return false }
        var updated = navigation
        let opened = updated.open(destination, in: store)
        if opened, updated.navigationEpoch != navigation.navigationEpoch {
            retireFeatureData()
        }
        navigation = updated
        if opened {
            publish(scope: scope, store: store)
        }
        return opened
    }

    func clearAuthority() {
        retireFeatureData()
        readGrants = nil
        navigation.clear()
    }

    func refuseUnverifiedLink() {
        navigation.refuseUnverifiedLink()
    }

    func dismissRefusal() {
        navigation.dismissRefusal()
    }

    private func retireFeatureData() {
        employee.setAccess(scope: nil)
        accessChanged(nil)
    }

    private func publish(scope: SessionScope, store: EntitlementStore) {
        guard let current = context(scope: scope, store: store) else {
            retireFeatureData()
            return
        }
        admitOwnRead(current)
        accessChanged(current)
    }

    private func admitOwnRead(_ current: HRSpaceFeatureContext) {
        guard current.destination.space == .employee,
              case let .linked(employeeID) = current.employeeIdentity,
              let readGrants
        else {
            // Management and limited shared Work Space have no own employee model.
            employee.setAccess(scope: nil)
            return
        }
        // The legacy read owner is admitted only for the selected own route.
        switch current.destination {
        case .employee(.home):
            employee.setAccess(scope: current.scope, grants: EmployeeReadGrants(home: readGrants.home, leave: .denied))
        case .employee(.leave):
            employee.setAccess(
                scope: current.scope,
                grants: EmployeeReadGrants(
                    home: .denied, leave: verifiedLeave(readGrants.leave, employeeID: employeeID)
                )
            )
        default:
            employee.setAccess(scope: nil)
        }
    }

    private func verifiedLeave(
        _ grant: OwnLeaveGrant,
        employeeID: UUID
    ) -> OwnLeaveGrant {
        switch grant {
        case .unknown, .denied: return grant
        case let .granted(subject):
            guard UUID(uuidString: subject) == employeeID else { return .unknown }
            return .granted(employeeID: employeeID.uuidString.lowercased())
        }
    }
}
