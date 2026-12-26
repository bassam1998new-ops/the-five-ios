import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import DesignSystem
import FeatureAuth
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

    var id: UUID {
        scope.generation
    }
}

/// Starts the app, follows the session, and decides which screen a person is on.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case starting
        /// The server closed this build, is under maintenance, or did not answer.
        case blocked(MobileLaunchGate)
        case running
    }

    /// How long permissions stay on screen without the server confirming them again.
    static let accessLifetime: TimeInterval = 15 * 60
    static let reconfirmEvery: TimeInterval = 5 * 60

    let auth: AuthFeatureModel
    let api: LiveAPI
    private(set) var phase: Phase = .starting
    private(set) var session: SessionState = .validating
    private(set) var workspace: Workspace? {
        didSet {
            // AuthSession rotates scope for any changed permission record; also fence revision
            // and launch features explicitly. Ordinary identical access refreshes retain the key.
            let replaced = workspace == nil || oldValue?.scope != workspace?.scope
                || oldValue?.authorityRevision != workspace?.authorityRevision
                || oldValue?.features != workspace?.features
            if replaced {
                payslipQuestions.retire()
                shiftTemplates.retire()
            }
        }
    }

    /// Signed in, but the permission record is missing or could not be confirmed for too long.
    private(set) var accessUnverified = false
    private(set) var isChecking = false
    /// A newer version exists and the person has not dismissed the notice.
    private(set) var recommendedUpdate: URL?
    /// Set while the account is refused for a suspended workspace, and until its outcome is seen.
    private(set) var accountDeletion: AccountDeletionFlow?
    var showsAccountDeletion = false
    var language: FiveAppLanguage {
        didSet { preferences.language = language }
    }

    var appearance: AppAppearance {
        didSet { preferences.appearance = appearance }
    }

    let screenLock: ScreenLockModel
    let checkinDevice: CheckinDevice?

    @ObservationIgnored private let owner: AuthSession
    @ObservationIgnored private let configuration: any LaunchConfigurationProviding
    @ObservationIgnored private let preferences: AppPreferences
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var features: Set<HRServerFeature> = []
    /// The sign-in the server had product updates for. Without any, their page is not listed.
    @ObservationIgnored private var updatesScope: SessionScope?
    @ObservationIgnored private var dismissedUpdate = false
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private let passwordLinks: any AuthWorkflowServing
    /// True once this run has seen an account, so the first "signed out" at launch is not a sign-out.
    @ObservationIgnored private var sawAccount = false
    @ObservationIgnored private var deletionLease: SuspendedAccountLease?
    @ObservationIgnored private var arrival: HRSpaceDestination?
    @ObservationIgnored private let payslipQuestions = PayslipQuestionStoreOwner()
    @ObservationIgnored private let shiftTemplates = ShiftTemplateStoreOwner()
    /// Observed: the screen follows it when the space changes.
    private var chosenSpace: (account: String, space: HRSpace)?

    init(
        connection: ServerConnection, store: any RefreshCredentialStore, preferences: AppPreferences,
        now: @escaping @Sendable () -> Date = { Date() },
        authenticator: any DeviceAuthenticating = DeviceAuthenticator(), locksAskOnTheirOwn: Bool = true,
        checkinDevice: CheckinDevice? = nil
    ) {
        owner = AuthSession(store: store, transport: connection.sessionTransport, now: now)
        auth = AuthFeatureModel(session: owner, workflow: connection.authWorkflow)
        api = connection.api(authorization: owner)
        configuration = connection.launchConfiguration
        self.preferences = preferences
        self.now = now
        self.checkinDevice = checkinDevice
        passwordLinks = connection.authWorkflow
        language = preferences.language
        appearance = preferences.appearance
        screenLock = ScreenLockModel(
            settings: preferences.screenLock, authenticator: authenticator, asksOnItsOwn: locksAskOnTheirOwn,
            save: { preferences.screenLock = $0 }
        )
    }

    // MARK: Launch and foreground

    /// Called when the app opens and every time it comes back.
    func activate() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let answer = await configuration.load()
        if answer.gate == .unavailable, phase == .running {
            // One lost answer does not close an app that was already allowed. The server refuses an
            // old build or a closed service on every other request too.
            await confirmAccess()
            return
        }
        guard answer.gate.admits else {
            phase = .blocked(answer.gate)
            workspace = nil
            return
        }
        if case let .updateRecommended(url, _) = answer.gate, !dismissedUpdate {
            recommendedUpdate = url
        } else {
            recommendedUpdate = nil
        }
        let enabled = HRServerFeature.enabled(answer.enabledFeatures)
        let changed = features != enabled
        features = enabled
        let first = phase != .running
        phase = .running
        observe()
        if first, workspace == nil {
            // No saved sign-in, or the server ended it: nothing is left to lock.
            if await owner.restore() == .signedOut {
                screenLock.reset()
            }
        } else {
            await confirmAccess()
        }
        if first || changed {
            await rebuild()
        }
    }

    func dismissUpdate() {
        dismissedUpdate = true
        recommendedUpdate = nil
    }

    /// Asks the server again whether this person still has the same access.
    func confirmAccess() async {
        switch await owner.state() {
        case .authorized: break
        case .unavailable:
            await owner.revalidate()
            return
        default: return
        }
        if await owner.reconfirm() {
            await rebuild()
        } else {
            expireIfNeeded()
        }
    }

    /// Keeps permissions fresh while the app is open.
    func keepAccessFresh() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(Self.reconfirmEvery))
            } catch {
                return
            }
            await confirmAccess()
        }
    }

    // MARK: Session

    private func observe() {
        guard observation == nil else { return }
        observation = Task { [weak self, owner] in
            for await next in await owner.stateChanges() {
                guard let self, !Task.isCancelled else { return }
                await apply(next)
            }
        }
    }

    private func apply(_ next: SessionState) async {
        switch next {
        case .signedOut where sawAccount:
            chosenSpace = nil
            arrival = nil
            sawAccount = false
            screenLock.reset()
            PrivateCopies.removeAll()
        case .signedOut, .validating: break
        default: sawAccount = true
        }
        if case let .authorized(scope) = next {
            if workspace?.scope != scope {
                workspace = nil
                arrival = nil
            }
            session = next
            await rebuild()
        } else {
            workspace = nil
            accessUnverified = false
            session = next
        }
        await followSuspension(next)
    }

    // MARK: Suspended account

    private func followSuspension(_ next: SessionState) async {
        switch next {
        case .refused(.workspaceSuspended):
            guard let lease = await owner.suspendedAccount(), lease != deletionLease else { return }
            dropAccountDeletion()
            deletionLease = lease
            accountDeletion = AccountDeletionFlow(
                access: api.suspendedAccountDeletion(lease, authorization: owner),
                report: { [weak self] in self?.report($0) }
            )
        case .validating, .unavailable:
            break
        case .signedOut:
            // A deleted account ends its own session. The open sheet still has to say what happened.
            if !showsAccountDeletion || accountDeletion?.holdsOutcome != true {
                dropAccountDeletion()
            }
        case .authorized, .needsMFA, .needsTerms, .refused:
            dropAccountDeletion()
        }
    }

    func accountDeletionClosed() {
        if session == .signedOut {
            dropAccountDeletion()
        }
    }

    private func dropAccountDeletion() {
        showsAccountDeletion = false
        accountDeletion = nil
        deletionLease = nil
    }

    private func rebuild() async {
        guard case let .authorized(scope) = session else { return }
        let record = await owner.authority(for: scope)
        guard session == .authorized(scope) else { return }
        guard let record else {
            workspace = nil
            accessUnverified = true
            return
        }
        accessUnverified = false
        let features = updatesScope == scope ? features : features.subtracting([.releaseNotes])
        workspace = Workspace(
            scope: scope, organizationName: record.organizationName, employeeID: record.employeeID,
            authorityRevision: record.revision, features: features,
            entitlements: EntitlementSession(
                scope: EntitlementScope(
                    userID: scope.userID, sessionID: scope.sessionID, organizationID: scope.organizationID,
                    personID: scope.personID, generation: scope.generation
                ),
                validUntil: now().addingTimeInterval(Self.accessLifetime),
                products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
                capabilities: Set(
                    HRWorkspaceAccess.capabilities(authority: record, features: features).map(\.rawValue)
                ),
                hrSpaceGrants: HRWorkspaceAccess.grants(authority: record, features: features)
            )
        )
        await lookForUpdates(scope)
    }

    /// Asked after the workspace is shown, so nothing waits for it. A failed answer is asked again next time.
    private func lookForUpdates(_ scope: SessionScope) async {
        guard features.contains(.releaseNotes), updatesScope != scope,
              case let .success(notes) = await api.releaseNotes(scope, arabic: language == .arabic), !notes.isEmpty
        else { return }
        updatesScope = scope
        await rebuild()
    }

    private func expireIfNeeded() {
        guard let workspace, !workspace.entitlements.isValid(at: now()) else { return }
        self.workspace = nil
        accessUnverified = true
    }

    func signOut() {
        screenLock.reset()
        PrivateCopies.removeAll()
        workspace = nil
        accessUnverified = false
        chosenSpace = nil
        dropAccountDeletion()
        Task { _ = await auth.signOut() }
    }

    func sendPasswordLink(to email: String) async throws {
        try await passwordLinks.requestPasswordReset(email: email)
    }

    /// The server just told a page something about the account itself.
    func report(_ problem: APIProblem) {
        switch problem.kind {
        case .signedOut:
            payslipQuestions.retire()
            shiftTemplates.retire()
            Task { await confirmAccess() }
        case .denied: Task { await confirmAccess() }
        case .updateRequired:
            payslipQuestions.retire()
            shiftTemplates.retire()
            Task { await activate() }
        default: break
        }
    }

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
}

// MARK: Spaces

extension AppModel {
    /// A view carrying a previous permission generation cannot navigate or expose its grants.
    /// Renewing an unchanged entitlement's expiry does not itself invalidate the view.
    private func currentWorkspace(for snapshot: Workspace) -> Workspace? {
        guard let current = workspace, current.scope == snapshot.scope, current.features == snapshot.features,
              current.authorityRevision == snapshot.authorityRevision,
              current.employeeID == snapshot.employeeID, current.organizationName == snapshot.organizationName,
              current.entitlements.isValid(at: now())
        else { return nil }
        return current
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

    func choose(_ space: HRSpace, in workspace: Workspace) {
        guard spaces(in: workspace).contains(space) else { return }
        if space != self.space(in: workspace) {
            payslipQuestions.retire()
            shiftTemplates.retire()
        }
        chosenSpace = (account(workspace), space)
    }

    /// Changes space, then opens a page there.
    func open(_ destination: HRSpaceDestination, in workspace: Workspace) {
        let space = destination.space
        guard destinations(in: workspace, space: space).contains(destination) else { return }
        arrival = destination
        choose(space, in: workspace)
    }

    /// The page the new space should start on, handed over once.
    func takeArrival() -> HRSpaceDestination? {
        defer { arrival = nil }
        return arrival
    }

    private func account(_ workspace: Workspace) -> String {
        [workspace.scope.userID, workspace.scope.organizationID, workspace.scope.personID, workspace.scope.sessionID]
            .joined(separator: "/")
    }
}
