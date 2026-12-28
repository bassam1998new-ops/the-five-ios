import CoreAuth
import CoreContracts
import CoreEntitlements
import FeatureHR
import Foundation

/// No page, device or credentials are retained here. Only one in-memory attempt for the exact
/// linked employee authority survives removing the Check-in destination when its feature turns off.
@MainActor
final class CheckinWorkspaceFlow {
    private var current: CheckinFlowStore?
    private var latestFlag: Bool?

    var needsConfigurationRefresh: Bool {
        current != nil
    }

    func follow(_ workspace: Workspace?) {
        guard let current else { return }
        guard let workspace, current.matches(
            scope: workspace.scope, authorityRevision: workspace.authorityRevision, employeeID: workspace.employeeID
        ) else { retire(); return }
        let linked = workspace.entitlements.hrSpaceGrant(for: .employee)?.destinations
            .contains(.employee(.checkIn)) == true
        if latestFlag == false {
            current.publish(enabled: false)
        } else if latestFlag == true, workspace.features.contains(.checkin), linked {
            current.publish(enabled: true)
        } else {
            // A transient workspace mismatch closes the epoch, not the contradiction latch.
            current.interrupt()
        }
    }

    /// A successfully read false flag closes the lease immediately, not after an awaited session check.
    func notePublishedFlag(_ enabled: Bool) {
        latestFlag = enabled
        if !enabled {
            current?.publish(enabled: false)
        }
    }

    func store(
        _ snapshot: Workspace, current admission: @escaping @MainActor @Sendable () -> Bool,
        featureRefused: @escaping @MainActor () -> Void
    ) -> CheckinFlowStore {
        guard admission() else {
            let stale = make(snapshot, enabled: false, current: { false }, featureRefused: {})
            stale.retire()
            return stale
        }
        if let current, current.matches(
            scope: snapshot.scope, authorityRevision: snapshot.authorityRevision, employeeID: snapshot.employeeID
        ) {
            // A view rendered while reconfirmation is pending must not republish its older snapshot.
            current.resumePresentation()
            return current
        }
        retire()
        let next = make(
            snapshot,
            enabled: latestFlag == true && snapshot.features.contains(.checkin),
            current: admission,
            featureRefused: featureRefused
        )
        current = next
        return next
    }

    private func make(
        _ snapshot: Workspace, enabled: Bool, current: @escaping @MainActor @Sendable () -> Bool,
        featureRefused: @escaping @MainActor () -> Void
    ) -> CheckinFlowStore {
        CheckinFlowStore(
            scope: snapshot.scope, authorityRevision: snapshot.authorityRevision, employeeID: snapshot.employeeID,
            enabled: enabled, current: current, featureRefused: featureRefused
        )
    }

    func interrupt() {
        current?.interrupt()
    }

    func retire() {
        current?.retire()
        current = nil
    }
}

extension AppModel {
    func checkinFlow(in snapshot: Workspace) -> CheckinFlowStore {
        let scope = snapshot.scope
        let revision = snapshot.authorityRevision
        let employee = snapshot.employeeID
        let admission: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self, let workspace, session == .authorized(scope), workspace.scope == scope,
                  workspace.authorityRevision == revision, workspace.employeeID == employee, employee != nil,
                  space(in: workspace) == .employee
            else { return false }
            return workspace.features.contains(.checkin)
                && destinations(in: workspace, space: .employee).contains(.employee(.checkIn))
        }
        guard isCurrentWorkspace(snapshot) else {
            let stale = CheckinFlowStore(
                scope: scope, authorityRevision: revision, employeeID: employee, enabled: false, current: { false }
            )
            stale.retire()
            return stale
        }
        return checkinState.store(snapshot, current: admission) { [weak self] in
            // A single refresh per exact contradiction, coalesced by activate's existing isChecking gate.
            Task { await self?.activate() }
        }
    }

    func refreshExistingScopeForCheckin() async {
        // Reuse the existing cadence only after a Check-in page has used this scope. No new timer.
        if checkinState.needsConfigurationRefresh {
            await activate()
        } else {
            await confirmAccess()
        }
    }
}
