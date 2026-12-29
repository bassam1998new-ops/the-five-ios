import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import FeatureHR
import Foundation
import Observation

/// What one signed-in account may see now. A new account or new permissions make a new workspace, and
/// the shell throws away every page of the old one.
struct Workspace: Identifiable, Equatable {
    let scope: SessionScope
    let organizationName: String
    let employeeID: UUID?
    let authorityRevision: Int
    let features: Set<HRServerFeature>
    let entitlements: EntitlementSession

    let id: UUID

    /// Construct the same server-confirmed, expiring workspace without handling session state.
    static func admitted(
        scope: SessionScope, record: SessionAuthority, features: Set<HRServerFeature>, validUntil: Date
    ) -> Self {
        Workspace(
            scope: scope, organizationName: record.organizationName, employeeID: record.employeeID,
            authorityRevision: record.revision, features: features,
            entitlements: EntitlementSession(
                scope: EntitlementScope(
                    userID: scope.userID, sessionID: scope.sessionID, organizationID: scope.organizationID,
                    personID: scope.personID, generation: scope.generation
                ),
                validUntil: validUntil,
                products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
                capabilities: Set(
                    HRWorkspaceAccess.capabilities(authority: record, features: features).map(\.rawValue)
                ),
                hrSpaceGrants: HRWorkspaceAccess.grants(authority: record, features: features)
            ), id: UUID()
        )
    }

    func withIdentity(_ identity: UUID) -> Self {
        Self(
            scope: scope, organizationName: organizationName, employeeID: employeeID,
            authorityRevision: authorityRevision, features: features, entitlements: entitlements, id: identity
        )
    }

    /// An expiry-only refresh retains the same authority; expiry validity is checked by AppModel.
    func hasSameAuthority(as snapshot: Self) -> Bool {
        scope == snapshot.scope && features == snapshot.features
            && authorityRevision == snapshot.authorityRevision
            && employeeID == snapshot.employeeID && organizationName == snapshot.organizationName
            && entitlements.hasSameGrants(as: snapshot.entitlements)
    }
}

extension SessionState {
    var isAuthorized: Bool {
        if case .authorized = self {
            return true
        }
        return false
    }
}

// MARK: - Workspace and route lifetimes

extension AppModel {
    /// Keep draft/retry keys shared across the inbox and bell only in this active authority.
    func payslipQuestionStore(in workspace: Workspace, space: HRSpace) -> PayslipQuestionStore {
        let isCurrent = currentWorkspace(for: workspace).flatMap { self.space(in: $0) } == space
        return payslipQuestions.store(
            scope: workspace.scope, authorityRevision: workspace.authorityRevision, space: space, isCurrent: isCurrent
        )
    }

    /// Keep an unresolved confirmed shift edit across route changes, but never across authority or active space
    /// changes.
    func shiftTemplateStore(in workspace: Workspace, space: HRSpace) -> ShiftTemplateStore {
        let isCurrent = currentWorkspace(for: workspace).flatMap { self.space(in: $0) } == space
        return shiftTemplates.store(
            scope: workspace.scope, authorityRevision: workspace.authorityRevision, space: space, isCurrent: isCurrent
        )
    }

    /// Hiring pages share only the original same-space pending intent.
    func interviewIntentStore(in workspace: Workspace, space: HRSpace) -> InterviewIntentStore {
        let isCurrent = currentWorkspace(for: workspace).flatMap { self.space(in: $0) } == space
            && space == .management && workspace.features.contains(.hiring)
        return interviewIntents.store(
            scope: workspace.scope, authorityRevision: workspace.authorityRevision, space: space, isCurrent: isCurrent
        )
    }

    /// A view carrying a previous permission generation cannot navigate or expose its grants.
    /// Renewing an unchanged entitlement's expiry does not itself invalidate the view.
    private func currentWorkspace(for snapshot: Workspace) -> Workspace? {
        guard hasCurrentConfiguration(), !signingOut, let current = workspace, current.id == snapshot.id,
              session == .authorized(current.scope), current.hasSameAuthority(as: snapshot) else { return nil }
        return current.entitlements.isValid(at: now()) ? current : nil
    }

    func isCurrentWorkspace(_ workspace: Workspace) -> Bool {
        currentWorkspace(for: workspace) != nil
    }

    /// Management first: someone who runs work lands on it, and can switch to their own space.
    func spaces(in workspace: Workspace) -> [HRSpace] {
        currentWorkspace(for: workspace)?.entitlements.hrSpaces(at: now()) ?? []
    }

    func destinations(in workspace: Workspace, space: HRSpace) -> [HRSpaceDestination] {
        currentWorkspace(for: workspace)?.entitlements.hrPages(in: space, at: now()) ?? []
    }

    func capabilities(in workspace: Workspace) -> Set<HRCapability> {
        guard let grants = currentWorkspace(for: workspace)?.entitlements else { return [] }
        return Set(HRCapability.allCases.filter { grants.can($0.rawValue, at: now()) })
    }

    func space(in workspace: Workspace) -> HRSpace? {
        let available = spaces(in: workspace)
        if let chosenSpace, chosenSpace.account == account(workspace), available.contains(chosenSpace.space) {
            return chosenSpace.space
        }
        return available.first
    }

    func clearUnavailableSpaceChoice(in workspace: Workspace) {
        guard let chosenSpace else { return }
        if chosenSpace.account != account(workspace) || !spaces(in: workspace).contains(chosenSpace.space) {
            self.chosenSpace = nil
        }
    }

    func choose(_ space: HRSpace, in workspace: Workspace) {
        guard spaces(in: workspace).contains(space) else { return }
        if space != self.space(in: workspace) {
            checkinState.interrupt()
            payslipQuestions.retire()
            shiftTemplates.retire()
            personDossiers.retire()
            billing.retire()
            interviewIntents.retire()
            approvalIntents.retire()
            payslipAvailability.retire()
            clearNavigationIntent()
            deletions.retireActive()
            arrival = nil
            lifetimes.begin(workspace: workspace, space: space, destinations: destinations(in: workspace, space: space))
        }
        chosenSpace = (account(workspace), space)
        if space == .employee {
            publishPayslipAvailability(in: workspace)
        }
    }

    /// Changes space, then opens a page there.
    func open(_ destination: HRSpaceDestination, in workspace: Workspace) {
        let space = destination.space
        guard destinations(in: workspace, space: space).contains(destination) else { return }
        choose(space, in: workspace)
        arrival = destination
    }

    /// The page the new space should start on, handed over once.
    func takeArrival() -> HRSpaceDestination? {
        defer { arrival = nil }
        guard let arrival, let workspace, space(in: workspace) == arrival.space,
              destinations(in: workspace, space: arrival.space).contains(arrival) else { return nil }
        return arrival
    }

    func featureRetirement(
        in workspace: Workspace, space: HRSpace, destination: HRSpaceDestination? = nil
    ) -> HRFeatureRetirement? {
        guard self.space(in: workspace) == space else { return nil }
        return lifetimes.token(workspace: workspace.id, space: space, destination: destination)
    }

    /// The exact old space view cannot change a returned space, even with an identical account.
    @discardableResult
    func activatePage(
        _ destination: HRSpaceDestination?, in workspace: Workspace, space: HRSpace, lease: HRFeatureRetirement,
        renew: Bool = false
    ) -> Bool {
        guard featureRetirement(in: workspace, space: space) === lease,
              destination.map({ destinations(in: workspace, space: space).contains($0) }) ?? true else { return false }
        let checkin = HRSpaceDestination.employee(.checkIn)
        let leavingCheckin = destination != checkin
        if leavingCheckin, lifetimes.token(workspace: workspace.id, space: space, destination: checkin) != nil {
            checkinState.interrupt()
        }
        if lifetimes.selectedDestination != destination || renew {
            if destination != .employee(.payslips) {
                pendingPayslip = nil
                selectedPayslip = nil
            }
            if pendingManagementRequest?.destination != destination {
                pendingManagementRequest = nil
            }
        }
        lifetimes.select(destination, renew: renew)
        return true
    }

    private func account(_ workspace: Workspace) -> WorkspaceAccount {
        WorkspaceAccount(scope: workspace.scope)
    }
}

/// A selection belongs to the exact signed-in account, not a string-concatenated identity or role name.
struct WorkspaceAccount: Equatable {
    private let user: String
    private let session: String
    private let organization: String
    private let person: String

    init(scope: SessionScope) {
        user = scope.userID
        session = scope.sessionID
        organization = scope.organizationID
        person = scope.personID
    }
}

/// The shell owns one space/toolbar lease and one active page lease. A tab group has no page until
/// its real destination opens. An ABA selection never revives the earlier page or space token.
@MainActor
@Observable
final class WorkspaceFeatureLifetimes {
    private var workspaceID: UUID?
    private var space: HRSpace?
    private var route: HRSpaceDestination?
    private var toolbar: HRFeatureRetirement?
    private var page: HRFeatureRetirement?

    func begin(workspace: Workspace, space: HRSpace, destinations: [HRSpaceDestination]) {
        retire()
        workspaceID = workspace.id
        self.space = space
        toolbar = HRFeatureRetirement()
        let tabs = HRSpaceTab.ordered(for: space)
        if let first = tabs.first(where: { tab in destinations.contains { $0.entry.tab == tab } }) {
            let members = destinations.filter { $0.entry.tab == first }
            select(first == .home || members.count == 1 ? members.first : nil)
        }
    }

    func select(_ destination: HRSpaceDestination?, renew: Bool = false) {
        guard renew || route != destination else { return }
        let previous = page
        page = nil
        route = nil
        previous?.retire()
        route = destination
        page = destination == nil ? nil : HRFeatureRetirement()
    }

    var selectedDestination: HRSpaceDestination? {
        route
    }

    func token(workspace: UUID, space: HRSpace, destination: HRSpaceDestination?) -> HRFeatureRetirement? {
        guard workspaceID == workspace, self.space == space else { return nil }
        if let destination {
            return route == destination ? page : nil
        }
        return toolbar
    }

    func retire() {
        let formerPage = page
        let formerToolbar = toolbar
        page = nil
        toolbar = nil
        workspaceID = nil
        route = nil
        space = nil
        formerPage?.retire()
        formerToolbar?.retire()
    }
}

/// The selected person's read/upload scopes depend on the live workspace, not the captured page context.
extension AppModel {
    func personDossierAdmission(in snapshot: Workspace, space: HRSpace) -> PersonDossierAdmission? {
        personDossiers.admission(scope: snapshot.scope, revision: snapshot.authorityRevision) { [weak self] area in
            guard let self, phase == .running, session == .authorized(snapshot.scope),
                  isCurrentWorkspace(snapshot), space == .management, self.space(in: snapshot) == space,
                  destinations(in: snapshot, space: space).contains(.management(.people)),
                  snapshot.features.contains(.people) else { return false }
            let pages = destinations(in: snapshot, space: space)
            switch area {
            case .record: return true
            case .leave: return snapshot.features.contains(.leave) && pages.contains(.management(.leaves))
            case .documents:
                return snapshot.features.contains(.documents) && pages.contains(.management(.documents))
            case .upload:
                return snapshot.features.isSuperset(of: [.documents, .uploads])
                    && pages.contains(.management(.documents))
                    && capabilities(in: snapshot).contains(.uploadEmployeeDocuments)
            }
        }
    }
}

extension AppModel {
    /// The page and generated client both consult today's admitted workspace, never the old Company
    /// model's captured feature flags. Same-authority expiry-only refreshes retain the lease.
    func billingAdmission(in snapshot: Workspace, space: HRSpace) -> BillingAdmission? {
        billing.admission(scope: snapshot.scope, authorityRevision: snapshot.authorityRevision) { [weak self] in
            guard let self, let current = workspace, isCurrentWorkspace(snapshot),
                  current.hasSameAuthority(as: snapshot),
                  session == .authorized(current.scope), space == .management,
                  current.features.contains(.billing), self.space(in: current) == space
            else { return false }
            return destinations(in: current, space: space).contains(.management(.settings))
        }
    }
}
