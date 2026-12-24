import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// Deleting the account. After a lost answer only the same request is ever sent again.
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

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void) {
        self.api = api
        self.scope = scope
        self.report = report
        write = SafeWrite { _, key in await api.deleteAccount(scope, key: key) }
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
        let problem = await state.load { await api.accountDeletionState(scope) }
        if let problem, problem.affectsAccount {
            report(problem)
        }
    }

    func submit() async {
        guard canSubmit else { return }
        await send()
    }

    /// The same request with the same key.
    func check() async {
        guard isUnconfirmed else { return }
        await send()
    }

    private func send() async {
        let wasUnconfirmed = isUnconfirmed
        if await write.send(Self.confirmation) != nil {
            isUnconfirmed = false
            return
        }
        guard let problem = write.problem else { return }
        if problem.leavesWriteUnconfirmed {
            isUnconfirmed = true
        } else if wasUnconfirmed, problem.kind == .signedOut {
            isUnconfirmed = false
            isProbablyDeleted = true
        } else if problem.kind == .conflict || problem.kind == .invalid {
            // A definite no. The server's current answer says why.
            isUnconfirmed = false
            await load()
        } else if !wasUnconfirmed, problem.affectsAccount {
            report(problem)
        }
    }
}
