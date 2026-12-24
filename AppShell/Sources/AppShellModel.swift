import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
import CoreObservability
import DesignSystem
import FeatureAuth
import FeatureHR
import Foundation
import Observation

/// The sole composition owner. No view or auth callback can assign protected access.
@MainActor
@Observable
final class AppShellModel {
    struct ReadAuthority {
        let snapshot: EntitlementSession
        let grants: EmployeeReadGrants
    }

    let auth: AuthFeatureModel
    let employee: EmployeeReadModel
    let isFixture: Bool
    private(set) var router: AppRouter
    private(set) var state: SessionState = .validating
    var language: FiveAppLanguage

    @ObservationIgnored private let session: AuthSession
    @ObservationIgnored private let authority: @MainActor (SessionScope) -> ReadAuthority?
    @ObservationIgnored private var didRestore = false
    @ObservationIgnored private var signingOut = false
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var observedRevision = 0

    init(
        session: AuthSession,
        workflow: any AuthWorkflowServing,
        employeeAPI: any EmployeeReadAPIProviding,
        language: FiveAppLanguage,
        policy: AppRoutingPolicy = .unverified,
        isFixture: Bool = false,
        authority: @escaping @MainActor (SessionScope) -> ReadAuthority? = { _ in nil }
    ) {
        self.session = session
        self.language = language
        self.isFixture = isFixture
        self.authority = authority
        auth = AuthFeatureModel(session: session, workflow: workflow)
        employee = EmployeeReadModel(api: employeeAPI, authorization: session)
        router = AppRouter(policy: policy)
    }

    /// A typed iOS launch gate and reviewed server address are required before creating any live transport.
    /// Today's generated contract provides neither an iOS gate nor a typed authority adapter.
    static func configured(
        gate: MobileLaunchGate,
        serverURL: URL?,
        language: FiveAppLanguage
    ) -> AppShellModel? {
        guard gate == .supported,
              let serverURL,
              serverURL.scheme?.lowercased() == "https",
              serverURL.host?.isEmpty == false,
              serverURL.user == nil, serverURL.password == nil,
              serverURL.query == nil, serverURL.fragment == nil
        else { return nil }
        let network = NetworkClient(observability: .shared)
        let session = AuthSession(
            store: KeychainRefreshCredentialStore(service: "space.thefive.app.session.\(serverURL.absoluteString)"),
            transport: GeneratedSessionTransport(network: network, serverURL: serverURL)
        )
        return AppShellModel(
            session: session,
            workflow: GeneratedAuthWorkflow(network: network, serverURL: serverURL),
            employeeAPI: EmployeeReadAPI(serverURL: serverURL, network: network, authorization: session),
            language: language
        )
    }

    func observeSession() async {
        let changes = await session.stateChanges()
        let restoreTask = Task {
            if !didRestore {
                didRestore = true
                await session.restore()
            }
        }
        defer { restoreTask.cancel() }

        for await next in changes {
            guard !Task.isCancelled else { return }
            observedRevision += 1
            await applySession(next)
        }
    }

    func changeLanguage(_ next: FiveAppLanguage) {
        language = next
        if !isFixture {
            UserDefaults.standard.set(next.rawValue, forKey: "employee-journey-language")
        }
    }

    func applyRouter(_ next: AppRouter) {
        // Every mutation from the shell, including refresh/expiry/background, goes through this binding.
        if next.store.scope != router.store.scope || next.store.session() == nil {
            employee.setAccess(scope: nil)
        }
        router = next
    }

    func refresh(_ ticket: EntitlementRefresh) async {
        guard !refreshing, !signingOut, case let .authorized(scope) = state,
              ticket.scope == Self.entitlementScope(scope)
        else { return }
        refreshing = true
        defer { refreshing = false }
        // Authority remains hidden while revalidation creates a fresh session generation.
        await session.revalidate()
        let current = await session.state()
        if current == .authorized(scope), await session.isCurrent(scope), !signingOut {
            resolveAuthority(scope, ticket: ticket)
        }
    }

    func signOut() {
        guard !signingOut else { return }
        signingOut = true
        clearProtectedAccess()
        state = .validating
        Task {
            _ = await auth.signOut()
            signingOut = false
        }
    }

    /// Only the credential owner is trusted. Callbacks are a prompt to clear, never to grant.
    func authChanged() async {
        let revision = observedRevision
        let current = await session.state()
        guard observedRevision == revision else { return }
        if case .authorized = current {
            return
        }
        clearProtectedAccess()
    }

    private func applySession(_ next: SessionState) async {
        guard case let .authorized(scope) = next else {
            clearProtectedAccess()
            state = next
            return
        }

        // Discard queued authorized snapshots if the actor already retired that generation.
        guard !signingOut, await session.isCurrent(scope), !signingOut else {
            clearProtectedAccess()
            state = .validating
            return
        }
        let entitlementScope = Self.entitlementScope(scope)
        if state == next, router.store.scope == entitlementScope {
            return
        }
        clearProtectedAccess()
        var updated = router
        updated.setScope(entitlementScope)
        let ticket = updated.beginRefresh()
        applyRouter(updated)
        state = next
        if let ticket {
            resolveAuthority(scope, ticket: ticket)
        }
    }

    private func resolveAuthority(_ scope: SessionScope, ticket: EntitlementRefresh) {
        guard !signingOut, state == .authorized(scope) else { return }
        var updated = router
        if let readAuthority = authority(scope), updated.accept(readAuthority.snapshot, for: ticket) {
            applyRouter(updated)
            employee.setAccess(scope: scope, grants: readAuthority.grants)
        } else {
            updated.fail(for: ticket)
            applyRouter(updated)
        }
    }

    private func clearProtectedAccess() {
        employee.setAccess(scope: nil)
        var updated = router
        updated.setScope(nil)
        router = updated
    }

    static func entitlementScope(_ scope: SessionScope) -> EntitlementScope {
        EntitlementScope(
            userID: scope.userID, sessionID: scope.sessionID, organizationID: scope.organizationID,
            personID: scope.personID, generation: scope.generation
        )
    }
}
