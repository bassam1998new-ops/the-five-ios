import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// Deleting the account. After a lost answer nothing is sent again until the server says whether the
/// account still exists. Deletion is one transaction there: all of it happened, or none of it.
@MainActor
@Observable
final class DeletionModel {
    static let confirmation = "DELETE"

    private(set) var state = LiveLoad<AccountDeletionState>()
    let write: SafeWrite<String, AccountDeletionReceipt>
    var typed = ""
    /// A send may have reached the server and no later answer has settled it.
    private(set) var isUnconfirmed = false
    /// The session ended while the outcome was unknown.
    private(set) var isProbablyDeleted = false
    /// A check found the account untouched after a lost answer.
    private(set) var isStillHere = false

    private(set) var isChecking = false
    private(set) var authorityRetired = false

    @ObservationIgnored private let gate: DeletionAccessGate
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(
        access: AccountDeletionAccess, permits: @escaping @MainActor @Sendable () -> Bool = { true },
        report: @escaping @MainActor (APIProblem) -> Void
    ) {
        let gate = DeletionAccessGate(access: access, permits: permits)
        self.gate = gate
        self.report = report
        write = SafeWrite { _, key in
            guard let access = gate.access, gate.permits() else { return .failure(.init(.signedOut)) }
            return await access.delete(key)
        }
    }

    convenience init(api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void) {
        self.init(access: api.accountDeletion(scope), report: report)
    }

    var receipt: AccountDeletionReceipt? {
        if case let .confirmed(value) = write.phase {
            return value
        }
        return nil
    }

    /// Nothing but the outcome may be shown, and the screen must not be swiped away.
    var isLocked: Bool {
        authorityRetired || write.isSending || isUnconfirmed || isProbablyDeleted || receipt != nil
    }

    var canSubmit: Bool {
        typed == Self.confirmation && !isLocked && state.value != nil && state.value?.block == nil
    }

    func load() async {
        // The account may be gone already. Asking about it again would only end the session.
        guard !isLocked, gate.permits(), let access = gate.access else { return }
        let problem = await state.load { await access.state() }
        if !authorityRetired, let problem, problem.affectsAccount {
            report(problem)
        }
    }

    func submit() async {
        // Check local workspace admission before SafeWrite marks the operation as sent.
        guard canSubmit, gate.permits() else { return }
        isStillHere = false
        await send()
    }

    /// Only reads. Asking again to delete could remove an account the person now wants to keep.
    func check() async {
        guard isUnconfirmed, !isChecking, !authorityRetired, gate.permits(), let access = gate.access else { return }
        isChecking = true
        defer { isChecking = false }
        let problem = await state.load { await access.state() }
        guard !authorityRetired else { return }
        if let problem {
            if problem.kind == .signedOut {
                isUnconfirmed = false
                isProbablyDeleted = true
            }
            return
        }
        guard state.value != nil else { return }
        write.retire()
        isUnconfirmed = false
        isStillHere = true
        typed = ""
    }

    /// Drop every draft, read and callable credential when the active scope is retired. An
    /// original send already in flight can finish with its own receipt, but nothing can start again.
    func retireAuthority() {
        guard !authorityRetired else { return }
        authorityRetired = true
        gate.access = nil
        gate.permits = { false }
        typed = ""
        state = LiveLoad<AccountDeletionState>()
        isStillHere = false
        isChecking = false
        isUnconfirmed = false
        isProbablyDeleted = false
        if !write.isSending, receipt == nil {
            write.retire()
        }
    }

    /// Independent dismissal/sign-out/new account: not even a late receipt may reappear.
    func discard() {
        retireAuthority()
        write.retire()
    }

    private func send() async {
        if await write.send(Self.confirmation) != nil {
            return
        }
        if authorityRetired {
            write.retire()
            return
        }
        guard let problem = write.problem else { return }
        if problem.leavesWriteUnconfirmed {
            isUnconfirmed = true
        } else if problem.kind == .conflict || problem.kind == .invalid {
            // A definite no. The server's current answer says why.
            await load()
        } else if problem.affectsAccount {
            report(problem)
        }
    }
}

/// The in-flight operation takes its one allowed access before awaiting; retirement removes
/// all subsequent access even if a stale view or a SafeWrite retry is still held.
@MainActor
private final class DeletionAccessGate {
    var access: AccountDeletionAccess?
    var permits: @MainActor @Sendable () -> Bool

    init(access: AccountDeletionAccess, permits: @escaping @MainActor @Sendable () -> Bool) {
        self.access = access
        self.permits = permits
    }
}
