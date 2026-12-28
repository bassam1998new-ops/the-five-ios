import CoreAuth
import CoreContracts
import CoreNetwork
import FeatureHR
import Foundation
import Observation

/// The root sheet owns this one flow. A workspace going away must not erase the outcome of
/// an already submitted deletion, or keep the old workspace or its authority on screen.
@MainActor
@Observable
final class AccountDeletionPresentation {
    private enum Admission: Equatable {
        case active(SessionScope)
        case suspended(SuspendedAccountLease)
    }

    private(set) var flow: AccountDeletionFlow?
    var shows = false
    @ObservationIgnored private var admission: Admission?
    @ObservationIgnored private var activeLease: UUID?

    func open(
        scope: SessionScope, api: LiveAPI, remainsAdmitted: @escaping @MainActor @Sendable () -> Bool,
        report: @escaping @MainActor (APIProblem) -> Void
    ) {
        if admission != .active(scope) {
            clear()
            admission = .active(scope)
            let lease = UUID()
            activeLease = lease
            let permits: @MainActor @Sendable () -> Bool = { [weak self] in
                guard let self, activeLease == lease else { return false }
                guard remainsAdmitted() else {
                    retireActive()
                    return false
                }
                return true
            }
            flow = AccountDeletionFlow(
                access: api.accountDeletion(scope, whileAdmitted: permits), permits: permits, report: report
            )
        }
        shows = true
    }

    func suspend(
        lease: SuspendedAccountLease, access: AccountDeletionAccess, report: @escaping @MainActor (APIProblem) -> Void
    ) {
        guard admission != .suspended(lease) else { return }
        clear()
        admission = .suspended(lease)
        flow = AccountDeletionFlow(access: access, report: report)
    }

    /// Called before the shell publishes another workspace or the sign-in screen. Only an
    /// already open, held active outcome can outlive its exact authority; no new call can use it.
    func follow(_ session: SessionState) {
        switch session {
        case let .authorized(scope):
            if admission != .active(scope) {
                clear()
            }
        case .validating, .unavailable, .signedOut:
            if case .active = admission {
                retireActive()
            } else if session == .signedOut, !shows || flow?.holdsOutcome != true {
                clear()
            }
        case .refused(.workspaceSuspended):
            if case .suspended = admission {
                break
            }
            clear()
        case .needsMFA, .needsTerms, .refused:
            clear()
        }
    }

    /// Workspace expiry or replacement can also retire active access without an auth signal.
    func retireActive(keepingOutcome: Bool = true) {
        guard case .active = admission else { return }
        activeLease = nil
        if keepingOutcome, shows, flow?.holdsOutcome == true {
            flow?.retireAuthority()
        } else {
            clear()
        }
    }

    func closed(session: SessionState) {
        shows = false
        if case let .active(scope) = admission {
            // Existing close/check safety: do not forget an uncertain send in the still authorized
            // account. A closed retired flow and every other active dismissal are discarded.
            if session != .authorized(scope) || flow?.needsCheck != true {
                clear()
            }
        } else if session == .signedOut {
            clear()
        }
    }

    func clear() {
        activeLease = nil
        flow?.discard()
        shows = false
        flow = nil
        admission = nil
    }
}

extension AppModel {
    /// The same current account and authority generation must still have a valid account page.
    /// Capture only authority metadata, not the retiring workspace or its private content.
    func deletionAdmission(in snapshot: Workspace) -> @MainActor @Sendable () -> Bool {
        let scope = snapshot.scope
        let revision = snapshot.authorityRevision
        let features = snapshot.features
        return { [weak self] in
            guard let self, let current = workspace, session == .authorized(scope), current.scope == scope,
                  current.authorityRevision == revision, current.features == features,
                  let space = space(in: current)
            else { return false }
            return destinations(in: current, space: space)
                .contains(space == .employee ? .employee(.me) : .management(.profile))
        }
    }
}
