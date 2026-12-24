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
    private(set) var admission = ForegroundAdmission()
    var language: FiveAppLanguage

    @ObservationIgnored private let session: AuthSession
    @ObservationIgnored private let authority: @MainActor (SessionScope) -> ReadAuthority?
    /// Nil outside the separately selected DEBUG synthetic space fixture.
    @ObservationIgnored private let spaceComposition: HRSpaceComposition?
    @ObservationIgnored private let spaceLanguageChanged: @MainActor (FiveAppLanguage) -> Void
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
        spacePolicy: HRSpaceRoutingPolicy? = nil,
        spaceAccessChanged: @escaping @MainActor (HRSpaceFeatureContext?) -> Void = { _ in },
        spaceLanguageChanged: @escaping @MainActor (FiveAppLanguage) -> Void = { _ in },
        authority: @escaping @MainActor (SessionScope) -> ReadAuthority? = { _ in nil }
    ) {
        self.session = session
        self.language = language
        self.isFixture = isFixture
        self.authority = authority
        self.spaceLanguageChanged = spaceLanguageChanged
        auth = AuthFeatureModel(session: session, workflow: workflow)
        let employeeModel = EmployeeReadModel(api: employeeAPI, authorization: session)
        employee = employeeModel
        router = AppRouter(policy: policy)
        #if DEBUG
        if isFixture, let spacePolicy {
            spaceComposition = HRSpaceComposition(
                policy: spacePolicy, employee: employeeModel, accessChanged: spaceAccessChanged
            )
        } else {
            spaceComposition = nil
        }
        #else
        spaceComposition = nil
        #endif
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
        if spaceComposition != nil {
            spaceLanguageChanged(next)
        }
        if !isFixture {
            UserDefaults.standard.set(next.rawValue, forKey: "employee-journey-language")
        }
    }

    func applyRouter(_ next: AppRouter) {
        guard admission.canAdmit else {
            clearProtectedAccess()
            return
        }
        // Every mutation from the shell, including refresh/expiry/background, goes through this binding.
        if next.store.scope != router.store.scope || next.store.session() == nil {
            employee.setAccess(scope: nil)
        }
        if let spaceComposition {
            let spaceAuthorityChanged = next.store.scope != router.store.scope
                || next.store.authorityRevision != router.store.authorityRevision
                || next.store.session() == nil
            if spaceAuthorityChanged {
                spaceComposition.clearAuthority()
            }
        }
        router = next
    }

    func sceneChanged(active: Bool) {
        guard admission.active != active else { return }
        let ticket = admission.transition(active: active)
        clearProtectedAccess()
        guard let ticket else { return }
        Task {
            let state = await session.state()
            guard admission.active, admission.epoch == ticket else { return }
            if case .authorized = state {
                await session.revalidate()
            }
            // Re-read only if a distinct event arrived; never admit a retired scene ticket.
            while admission.active, admission.epoch == ticket {
                let revision = observedRevision
                let latest = await session.state()
                guard admission.active, admission.epoch == ticket else { return }
                if revision != observedRevision {
                    continue
                }
                guard admission.finish(ticket) else { return }
                await applySession(latest)
                return
            }
        }
    }

    func refresh(_ ticket: EntitlementRefresh) async {
        guard admission.canAdmit, !refreshing, !signingOut, case let .authorized(scope) = state,
              ticket.scope == Self.entitlementScope(scope)
        else { return }
        refreshing = true
        defer { refreshing = false }
        // Authority remains hidden while revalidation creates a fresh session generation.
        await session.revalidate()
        let current = await session.state()
        if current == .authorized(scope), await session.isCurrent(scope), admission.canAdmit, !signingOut {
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

        guard admission.canAdmit, !signingOut else {
            clearProtectedAccess()
            state = next
            return
        }
        let entitlementScope = Self.entitlementScope(scope)
        let revision = observedRevision
        let epoch = admission.epoch
        // Retain only an eligible destination identifier, never a protected row or view.
        // Even a same-scope queued event can suspend for renewal. Hide and clear *before*
        // the actor hop, so later retirement events cannot be held behind visible data.
        let previousRoute = router.store.scope == entitlementScope ? router.visibleRoute() : nil
        clearProtectedAccess()
        state = .validating

        // Exact actor-owned scope, with renewal if needed. A queued retired generation
        // cannot renew or reopen protected content.
        let current = await session.prepareRead(for: scope)
        guard revision == observedRevision, admission.canAdmit, admission.epoch == epoch, !signingOut else {
            return
        }
        guard current else { return }
        var updated = router
        updated.setScope(entitlementScope)
        let ticket = updated.beginRefresh()
        applyRouter(updated)
        state = next
        if let ticket {
            resolveAuthority(scope, ticket: ticket)
            // Reopen the old tab only after fresh authority expressly permits it under
            // the identical scope. Its employee content still loads from scratch.
            if let previousRoute, router.store.scope == entitlementScope {
                restorePermittedRoute(previousRoute)
            }
        }
    }

    private func restorePermittedRoute(_ route: AppRoute) {
        guard router.availableRoutes().contains(route) else { return }
        var restored = router
        restored.open(route)
        applyRouter(restored)
    }

    private func resolveAuthority(_ scope: SessionScope, ticket: EntitlementRefresh) {
        guard admission.canAdmit, !signingOut, state == .authorized(scope) else { return }
        var updated = router
        if let readAuthority = authority(scope), updated.accept(readAuthority.snapshot, for: ticket) {
            applyRouter(updated)
            if let spaceComposition {
                spaceComposition.admit(scope: scope, store: router.store, grants: readAuthority.grants)
            } else {
                employee.setAccess(scope: scope, grants: readAuthority.grants)
            }
        } else {
            updated.fail(for: ticket)
            applyRouter(updated)
        }
    }

    private func clearProtectedAccess() {
        employee.setAccess(scope: nil)
        spaceComposition?.clearAuthority()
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

extension AppShellModel {
    var usesSpaceNavigation: Bool {
        spaceComposition != nil
    }

    var spaceShellState: AuthenticatedShellState {
        guard spaceComposition != nil, admission.canAdmit, !signingOut else { return .unavailable }
        switch router.store.state {
        case .signedOut: return .signedOut
        case .loading: return .loading
        case .unavailable: return .unavailable
        case .ready:
            guard router.store.session() != nil else { return .unavailable }
            return spaceFeatureContext() == nil ? .noProduct : .ready
        }
    }

    var availableHRSpaces: [HRSpace] {
        guard spaceFeatureContext() != nil, let spaceComposition else { return [] }
        return spaceComposition.navigation.availableSpaces(in: router.store)
    }

    var availableSpaceDestinations: [HRSpaceDestination] {
        guard let current = spaceFeatureContext(), let spaceComposition else { return [] }
        return spaceComposition.navigation.availableDestinations(in: router.store, space: current.destination.space)
    }

    var employeeSpaceIdentity: HREmployeeIdentity {
        guard availableHRSpaces.contains(.employee) else { return .unknown }
        return router.store.session()?.hrSpaceGrant(for: .employee)?.employeeIdentity ?? .unknown
    }

    var refusedSpaceDestination: Bool {
        spaceComposition?.navigation.refusedDestination == true
    }

    func spaceFeatureContext(for destination: HRSpaceDestination? = nil) -> HRSpaceFeatureContext? {
        guard admission.canAdmit, !signingOut, case let .authorized(scope) = state else { return nil }
        return spaceComposition?.context(scope: scope, store: router.store, destination: destination)
    }

    /// Feature consumers can recheck both the actor and the current space lease after an await.
    func isCurrentSpaceContext(_ context: HRSpaceFeatureContext) async -> Bool {
        guard spaceFeatureContext(for: context.destination) == context else { return false }
        let current = await session.isCurrent(context.scope)
        return current && !Task.isCancelled && spaceFeatureContext(for: context.destination) == context
    }

    @discardableResult
    func selectHRSpace(_ space: HRSpace) -> Bool {
        guard let current = spaceFeatureContext(), let spaceComposition else { return false }
        return spaceComposition.select(space: space, scope: current.scope, store: router.store)
    }

    @discardableResult
    func openSpaceDestination(_ destination: HRSpaceDestination) -> Bool {
        guard let current = spaceFeatureContext(), let spaceComposition else { return false }
        return spaceComposition.open(destination, scope: current.scope, store: router.store)
    }

    func refreshSpaceAuthority() {
        guard usesSpaceNavigation, admission.canAdmit, !refreshing, !signingOut,
              case let .authorized(scope) = state, router.store.scope == Self.entitlementScope(scope)
        else { return }
        var updated = router
        if let ticket = updated.beginRefresh() {
            applyRouter(updated)
            Task { await refresh(ticket) }
        }
    }

    /// A verified feature-source conflict must clear access before the user retries.
    func retireSpaceAuthorityForConflict() {
        guard usesSpaceNavigation else { return }
        var updated = router
        updated.invalidate()
        applyRouter(updated)
    }

    func expireSpaceAuthority() {
        guard usesSpaceNavigation else { return }
        var updated = router
        if updated.expire() {
            applyRouter(updated)
        }
    }

    func refuseUnverifiedSpaceLink() {
        spaceComposition?.refuseUnverifiedLink()
    }

    func dismissSpaceRefusal() {
        spaceComposition?.dismissRefusal()
    }
}
