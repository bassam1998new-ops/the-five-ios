import CoreAuth
import CoreContracts
import FeatureHR
import Foundation

/// In-memory navigation metadata only. No document, row, file, credential or amount survives backgrounding.
struct WorkspaceNavigationIntent {
    let scope: SessionScope
    let revision: Int
    let employeeID: UUID?
    let space: HRSpace
    let destination: HRSpaceDestination
    let payslipID: UUID?
}

extension ManagementRequestRoute {
    var destination: HRSpaceDestination {
        switch self {
        case .inbox: .management(.requests)
        case .teamLeave: .management(.leaves)
        }
    }
}

extension AppModel {
    func approvalIntentStore(in workspace: Workspace, space: HRSpace) -> ApprovalIntentStore {
        approvalIntents.store(
            scope: workspace.scope, authorityRevision: workspace.authorityRevision, space: space,
            isCurrent: self.space(in: workspace) == space && space == .management
        )
    }

    func publishPayslipAvailability(in workspace: Workspace) {
        guard space(in: workspace) == .employee, workspace.employeeID != nil else {
            payslipAvailability.retire()
            return
        }
        payslipAvailability.publish(
            scope: workspace.scope, employeeID: workspace.employeeID, authorityRevision: workspace.authorityRevision,
            flag: workspace.features.contains(.payslipPDF) && destinations(in: workspace, space: .employee)
                .contains(.employee(.payslips))
        )
    }

    func rememberBackgroundNavigation() {
        savedNavigation = nil
        guard let workspace, let space = space(in: workspace), let destination = lifetimes.selectedDestination,
              destinations(in: workspace, space: space).contains(destination) else { return }
        savedNavigation = WorkspaceNavigationIntent(
            scope: workspace.scope, revision: workspace.authorityRevision, employeeID: workspace.employeeID,
            space: space, destination: destination,
            payslipID: destination == .employee(.payslips) ? selectedPayslip : nil
        )
    }

    func restoreNavigation(in workspace: Workspace) {
        defer { savedNavigation = nil }
        guard let savedNavigation, workspace.scope == savedNavigation.scope,
              workspace.authorityRevision == savedNavigation.revision,
              workspace.employeeID == savedNavigation.employeeID,
              space(in: workspace) == savedNavigation.space,
              destinations(in: workspace, space: savedNavigation.space).contains(savedNavigation.destination)
        else { return }
        arrival = savedNavigation.destination
        let restoresPayslip = savedNavigation.destination == .employee(.payslips) && workspace.employeeID != nil
        if restoresPayslip, workspace.features.contains(.payslips), workspace.features.contains(.payslipPDF) {
            pendingPayslip = savedNavigation.payslipID
        }
    }

    func clearNavigationIntent() {
        savedNavigation = nil
        pendingManagementRequest = nil
        pendingPayslip = nil
        selectedPayslip = nil
        arrival = nil
    }

    func prepareManagementRequest(_ request: ManagementRequestRoute, in workspace: Workspace) -> HRSpaceDestination? {
        let destination = request.destination
        guard destinations(in: workspace, space: .management).contains(destination) else { return nil }
        if space(in: workspace) != .management { open(destination, in: workspace) }
        pendingManagementRequest = request
        return destination
    }

    func consumeManagementRequest(_ route: ManagementRequestRoute) -> Bool {
        guard pendingManagementRequest == route else { return false }
        pendingManagementRequest = nil
        return true
    }

    func noteOwnPayslipSelection(_ id: UUID?, in workspace: Workspace, lease: HRFeatureRetirement) {
        guard featureRetirement(in: workspace, space: .employee, destination: .employee(.payslips)) === lease else {
            return
        }
        selectedPayslip = id
    }

    func consumeRequestedPayslip(_ id: UUID) -> Bool {
        guard pendingPayslip == id else { return false }
        pendingPayslip = nil
        return true
    }
}
