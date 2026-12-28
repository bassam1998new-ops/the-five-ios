import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import DesignSystem
import FeatureAuth
import FeatureHR
import Foundation
import Observation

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
            if !preservingPayslipAvailability, workspace == nil {
                payslipAvailability.retire()
            }
            // Publication of a new workspace compares exact scope/revision/employee in the owner;
            // a transient nil during background cannot unlock an unchanged canonical refusal.
            if preservingCheckinIntent, workspace == nil {
                checkinState.interrupt()
            } else {
                checkinState.follow(workspace)
            }
            guard oldValue?.id != workspace?.id || workspace == nil else { return }
            lifetimes.retire()
            arrival = nil
            payslipQuestions.retire()
            shiftTemplates.retire()
            personDossiers.retire()
            billing.retire()
            interviewIntents.retire()
            approvalIntents.retire()
            pendingManagementRequest = nil
            pendingPayslip = nil
            selectedPayslip = nil
            if workspace == nil {
                deletions.retireActive()
            } else if oldValue != nil {
                deletions.retireActive(keepingOutcome: false)
            }
            if let workspace {
                clearUnavailableSpaceChoice(in: workspace)
            }
            if let workspace, let active = space(in: workspace) {
                lifetimes.begin(
                    workspace: workspace, space: active, destinations: destinations(in: workspace, space: active)
                )
            }
        }
    }

    /// Signed in, but the permission record is missing or could not be confirmed for too long.
    private(set) var accessUnverified = false
    private(set) var isChecking = false
    /// A newer version exists and the person has not dismissed the notice.
    private(set) var recommendedUpdate: URL?
    var accountDeletion: AccountDeletionFlow? {
        deletions.flow
    }

    var showsAccountDeletion: Bool {
        get { deletions.shows }
        set { deletions.shows = newValue }
    }

    var language: FiveAppLanguage {
        didSet { preferences.language = language }
    }

    var appearance: AppAppearance {
        didSet { preferences.appearance = appearance }
    }

    let screenLock: ScreenLockModel
    let checkinDevice: CheckinDevice?

    @ObservationIgnored private let owner: AuthSession
    @ObservationIgnored let configuration: any LaunchConfigurationProviding
    @ObservationIgnored private let preferences: AppPreferences
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored var configurationUntil: Date?
    @ObservationIgnored var authorityUntil: Date?
    @ObservationIgnored var features: Set<HRServerFeature> = []
    @ObservationIgnored var foreground = true
    @ObservationIgnored var foregroundEpoch = UUID()
    @ObservationIgnored var activation: Task<Void, Never>?
    @ObservationIgnored var activationID: UUID?
    @ObservationIgnored var confirmation: Task<Void, Never>?
    @ObservationIgnored var confirmationID: UUID?
    @ObservationIgnored var restored = false
    @ObservationIgnored var signingOut = false
    @ObservationIgnored let lifetimes = WorkspaceFeatureLifetimes()
    /// The sign-in the server had product updates for. Without any, their page is not listed.
    @ObservationIgnored private var updatesScope: SessionScope?
    @ObservationIgnored private var notesLookup: Task<Void, Never>?
    @ObservationIgnored private var notesLookupID: UUID?
    @ObservationIgnored private var dismissedUpdate = false
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private let passwordLinks: any AuthWorkflowServing
    /// True once this run has seen an account, so the first "signed out" at launch is not a sign-out.
    @ObservationIgnored private var sawAccount = false
    @ObservationIgnored let deletions = AccountDeletionPresentation()
    @ObservationIgnored var arrival: HRSpaceDestination?
    @ObservationIgnored let payslipQuestions = PayslipQuestionStoreOwner()
    @ObservationIgnored let shiftTemplates = ShiftTemplateStoreOwner()
    @ObservationIgnored let checkinState = CheckinWorkspaceFlow()
    @ObservationIgnored let personDossiers = PersonDossierAdmissionOwner()
    @ObservationIgnored let billing = BillingAdmissionOwner()
    @ObservationIgnored let interviewIntents = InterviewIntentStoreOwner()
    @ObservationIgnored private var preservingCheckinIntent = false
    @ObservationIgnored private var preservingPayslipAvailability = false
    @ObservationIgnored let payslipAvailability = PayslipPDFAvailability()
    @ObservationIgnored let approvalIntents = ApprovalIntentStoreOwner()
    @ObservationIgnored var savedNavigation: WorkspaceNavigationIntent?
    @ObservationIgnored var pendingManagementRequest: ManagementRequestRoute?
    @ObservationIgnored var pendingPayslip: UUID?
    @ObservationIgnored var selectedPayslip: UUID?
    /// Observed: the screen follows it when the space changes.
    var chosenSpace: (account: WorkspaceAccount, space: HRSpace)?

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
}

// MARK: Session

extension AppModel {
    /// The launch coordinator can withdraw presentation, but only the session owner builds it.
    func withdrawWorkspace(preservingCheckinIntent: Bool = false, preservingPayslipAvailability: Bool = false) {
        self.preservingCheckinIntent = preservingCheckinIntent
        self.preservingPayslipAvailability = preservingPayslipAvailability
        personDossiers.suspend()
        workspace = nil
        self.preservingCheckinIntent = false
        self.preservingPayslipAvailability = false
        accessUnverified = session.isAuthorized
    }

    func setChecking(_ checking: Bool) {
        isChecking = checking
    }

    func publishConfigurationGate(_ gate: MobileLaunchGate) {
        phase = gate.admits ? .running : .blocked(gate)
        if case let .updateRecommended(url, _) = gate, !dismissedUpdate {
            recommendedUpdate = url
        } else {
            recommendedUpdate = nil
        }
    }

    func dismissUpdate() {
        dismissedUpdate = true
        recommendedUpdate = nil
    }

    func restoreInitialSession() async -> SessionState {
        await owner.restore()
    }

    func sessionForConfirmation() async -> SessionState {
        await owner.state()
    }

    func reconfirmSession() async -> Bool {
        await owner.reconfirm()
    }

    func retrySession() async {
        await owner.revalidate()
    }

    func clearAvailableUpdates() {
        updatesScope = nil
        cancelNotesLookup()
    }

    func cancelNotesLookup() {
        notesLookup?.cancel()
        notesLookup = nil
        notesLookupID = nil
    }

    func observe() {
        guard observation == nil else { return }
        observation = Task { [weak self, owner] in
            for await next in await owner.stateChanges() {
                guard let self, !Task.isCancelled else { return }
                await apply(next)
            }
        }
    }

    private func apply(_ next: SessionState) async {
        if case let .authorized(scope) = next {
            // Ordered non-authorized events still retire data, but a queued old authorized event
            // cannot re-open it after the actor or the local sign-out has already moved on.
            let epoch = foregroundEpoch
            guard !signingOut, await owner.state() == next, !signingOut else { return }
            let changed = session != next
            deletions.follow(next)
            sawAccount = true
            if workspace?.scope != scope {
                clearAvailableUpdates()
                workspace = nil
                arrival = nil
            }
            session = next
            guard changed, epoch == foregroundEpoch, hasCurrentConfiguration() else { return }
            authorityUntil = now().addingTimeInterval(Self.accessLifetime)
            await rebuild(scope: scope, epoch: epoch)
            return
        }
        deletions.follow(next)
        clearAvailableUpdates()
        clearNavigationIntent()
        authorityUntil = nil
        workspace = nil
        accessUnverified = false
        session = next
        switch next {
        case .signedOut where sawAccount || signingOut:
            chosenSpace = nil
            arrival = nil
            sawAccount = false
            signingOut = false
            screenLock.reset()
            PrivateCopies.removeAll()
        case .signedOut, .validating: break
        default: sawAccount = true
        }
        if next == .refused(.workspaceSuspended), let lease = await owner.suspendedAccount(), session == next {
            deletions.suspend(lease: lease, access: api.suspendedAccountDeletion(
                lease,
                authorization: owner
            )) { [weak self] in
                self?.report($0)
            }
        }
    }

    func openAccountDeletion(in workspace: Workspace, space: HRSpace) {
        let admits = deletionAdmission(in: workspace)
        guard self.space(in: workspace) == space, admits() else { return }
        deletions.open(scope: workspace.scope, api: api, remainsAdmitted: admits) { [weak self] in
            self?.report($0)
        }
    }

    func accountDeletionClosed() {
        deletions.closed(session: session)
    }

    func rebuild(scope: SessionScope, epoch: UUID, lookUpNotes: Bool = true) async {
        guard canRebuild(scope: scope, epoch: epoch) else { return }
        let record = await owner.authority(for: scope)
        guard canRebuild(scope: scope, epoch: epoch), await owner.state() == .authorized(scope),
              let validUntil = admissionDeadline(scope: scope, epoch: epoch) else { return }
        guard let record else {
            workspace = nil
            accessUnverified = true
            return
        }
        accessUnverified = false
        let enabled = updatesScope == scope ? features : features.subtracting([.releaseNotes])
        let candidate = Workspace.admitted(scope: scope, record: record, features: enabled, validUntil: validUntil)
        let previous = workspace
        if let previous, previous.entitlements.isValid(at: now()), previous.hasSameAuthority(as: candidate) {
            workspace = candidate.withIdentity(previous.id)
        } else {
            workspace = candidate
        }
        personDossiers.verifiedWorkspace()
        if let workspace {
            publishPayslipAvailability(in: workspace)
            restoreNavigation(in: workspace)
        }
        if lookUpNotes {
            scheduleNotesLookup(scope, epoch: epoch)
        }
    }

    private func admissionDeadline(scope: SessionScope, epoch: UUID) -> Date? {
        guard foregroundEpoch == epoch, !signingOut, session == .authorized(scope), hasCurrentConfiguration(),
              let configurationUntil, let authorityUntil else { return nil }
        let deadline = min(configurationUntil, authorityUntil)
        return deadline > now() ? deadline : nil
    }

    private func canRebuild(scope: SessionScope, epoch: UUID) -> Bool {
        admissionDeadline(scope: scope, epoch: epoch) != nil
    }

    /// Release-note IO must not serialize the lossless auth-state observer behind an optional read.
    private func scheduleNotesLookup(_ scope: SessionScope, epoch: UUID) {
        guard features.contains(.releaseNotes), updatesScope != scope, notesLookupID == nil else { return }
        let id = UUID()
        notesLookupID = id
        notesLookup = Task { [weak self] in
            guard let self else { return }
            await lookForUpdates(scope, epoch: epoch, id: id)
            if notesLookupID == id {
                notesLookup = nil
                notesLookupID = nil
            }
        }
    }

    private func lookForUpdates(_ scope: SessionScope, epoch: UUID, id: UUID) async {
        guard canRebuild(scope: scope, epoch: epoch),
              case let .success(notes) = await api.releaseNotes(scope, arabic: language == .arabic), !notes.isEmpty,
              notesLookupID == id, canRebuild(scope: scope, epoch: epoch),
              features.contains(.releaseNotes) else { return }
        updatesScope = scope
        await rebuild(scope: scope, epoch: epoch, lookUpNotes: false)
    }

    func signOut() {
        signingOut = true
        clearNavigationIntent()
        authorityUntil = nil
        invalidateConfirmation()
        screenLock.reset()
        PrivateCopies.removeAll()
        workspace = nil
        accessUnverified = false
        chosenSpace = nil
        deletions.clear()
        Task {
            let ended = await auth.signOut()
            if signingOut, ended == .signedOut {
                // The actor may already have ended the account; a duplicate signedOut emits no event.
                await apply(.signedOut)
            }
        }
    }

    func sendPasswordLink(to email: String) async throws {
        try await passwordLinks.requestPasswordReset(email: email)
    }

    /// The server just told a page something about the account itself.
    func report(_ problem: APIProblem) {
        switch problem.kind {
        case .signedOut, .denied:
            clearNavigationIntent()
            invalidateConfirmation()
            workspace = nil
            authorityUntil = nil
            accessUnverified = session.isAuthorized
            Task { await confirmAccess() }
        case .updateRequired:
            invalidateActivation()
            closeConfiguration(.unavailable)
            Task { await activate() }
        default: break
        }
    }
}
