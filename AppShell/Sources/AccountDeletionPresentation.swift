import CoreAuth
import CoreNetwork
import FeatureHR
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

    func open(
        scope: SessionScope, access: AccountDeletionAccess, report: @escaping @MainActor (APIProblem) -> Void
    ) {
        if admission != .active(scope) {
            clear()
            admission = .active(scope)
            flow = AccountDeletionFlow(access: access, report: report)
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
        flow?.discard()
        shows = false
        flow = nil
        admission = nil
    }
}
