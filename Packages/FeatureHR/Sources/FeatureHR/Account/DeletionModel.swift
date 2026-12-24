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

    let state = LiveLoad<AccountDeletionState>()
    let write: SafeWrite<String, AccountDeletionReceipt>
    var typed = ""
    /// A send may have reached the server and no later answer has settled it.
    private(set) var isUnconfirmed = false
    /// The session ended while the outcome was unknown.
    private(set) var isProbablyDeleted = false
    /// A check found the account untouched after a lost answer.
    private(set) var isStillHere = false

    private(set) var isChecking = false

    @ObservationIgnored private let access: AccountDeletionAccess
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(access: AccountDeletionAccess, report: @escaping @MainActor (APIProblem) -> Void) {
        self.access = access
        self.report = report
        write = SafeWrite { _, key in await access.delete(key) }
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
        write.isSending || isUnconfirmed || isProbablyDeleted || receipt != nil
    }

    var canSubmit: Bool {
        typed == Self.confirmation && !isLocked && state.value != nil && state.value?.block == nil
    }

    func load() async {
        // The account may be gone already. Asking about it again would only end the session.
        guard !isLocked else { return }
        let problem = await state.load { await access.state() }
        if let problem, problem.affectsAccount {
            report(problem)
        }
    }

    func submit() async {
        guard canSubmit else { return }
        isStillHere = false
        await send()
    }

    /// Only reads. Asking again to delete could remove an account the person now wants to keep.
    func check() async {
        guard isUnconfirmed, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let problem = await state.load { await access.state() }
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

    private func send() async {
        if await write.send(Self.confirmation) != nil {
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
