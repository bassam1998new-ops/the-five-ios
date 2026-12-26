import CoreAuth
import CoreNetwork
import Foundation
import Observation

enum SessionsNotice: Equatable {
    case signedOut(name: String)
    case notListed(name: String)
    case othersSignedOut
    case othersStillListed
    case othersUnverified
    case noOtherDevices
    case failed(message: String?)
}

@MainActor
@Observable
final class SessionsModel {
    static let pageSize = 4

    let sessions = LiveLoad<[AccountSession]>()
    let others: SafeWrite<String, Int>
    private(set) var notice: SessionsNotice?
    private(set) var busyID: String?
    private(set) var isChecking = false
    var visibleCount = pageSize

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void) {
        self.api = api
        self.scope = scope
        self.report = report
        others = SafeWrite { _, key in
            let result = await api.signOutOtherSessions(scope, key: key)
            if case let .failure(problem) = result, problem.affectsAccount {
                report(problem)
            }
            return result
        }
    }

    var isBusy: Bool {
        isChecking || busyID != nil || others.isSending || sessions.isLoading
    }

    var canAct: Bool {
        !isBusy && others.unconfirmedDraft == nil && sessions.problem == nil && sessions.value != nil
    }

    func load() async {
        guard !isBusy else { return }
        _ = await refresh()
    }

    private func refresh() async -> Bool {
        let problem = await sessions.load { await api.accountSessions(scope) }
        if let problem, problem.affectsAccount {
            others.retire()
            notice = nil
            if problem.kind == .updateRequired {
                await sessions.load(fresh: true) { .failure(problem) }
            }
            report(problem)
        }
        return sessions.problem == nil && !sessions.isLoading && sessions.value != nil && !Task.isCancelled
    }

    func signOut(_ session: AccountSession, name: String) async {
        guard canAct, !session.isCurrent, session.id != scope.sessionID,
              sessions.value?.contains(where: { $0.id == session.id && !$0.isCurrent }) == true
        else { return }
        busyID = session.id
        notice = nil
        defer { busyID = nil }
        guard await refresh() else {
            if await api.accountScopeIsCurrent(scope) { notice = .failed(message: sessions.problem?.message) }
            return
        }
        guard sessions.value?.contains(where: { $0.id == session.id && !$0.isCurrent }) == true else {
            notice = .notListed(name: name)
            return
        }
        let result = await api.signOutSession(scope, id: session.id)
        if case let .failure(problem) = result, problem.affectsAccount {
            report(problem)
        }
        let refreshed = await refresh()
        guard await api.accountScopeIsCurrent(scope) else {
            notice = nil
            return
        }
        guard refreshed, sessions.value?.contains(where: { $0.id == session.id }) == false else {
            notice = .failed(message: sessions.problem?.message)
            return
        }
        switch result {
        case .success: notice = .signedOut(name: name)
        // A lost response plus absence is not proof that our request caused the sign-out.
        case .failure: notice = .notListed(name: name)
        }
    }

    func signOutOthers() async {
        guard canAct, sessions.value?.contains(where: { !$0.isCurrent }) == true else { return }
        notice = nil
        isChecking = true
        defer { isChecking = false }
        guard await refresh() else {
            if await api.accountScopeIsCurrent(scope) { notice = .failed(message: sessions.problem?.message) }
            return
        }
        guard sessions.value?.contains(where: { !$0.isCurrent }) == true else {
            notice = .noOtherDevices
            return
        }
        await others.send("others")
        await finishOthers()
    }

    /// Check the original stable key only after the current session list can be verified.
    func retryOthers() async {
        guard !isBusy, others.unconfirmedDraft != nil else { return }
        notice = nil
        isChecking = true
        defer { isChecking = false }
        guard await refresh(), others.unconfirmedDraft != nil else {
            if await api.accountScopeIsCurrent(scope) { notice = .failed(message: sessions.problem?.message) }
            return
        }
        await others.retry()
        await finishOthers()
    }

    private func finishOthers() async {
        guard await api.accountScopeIsCurrent(scope) else {
            others.retire()
            notice = nil
            return
        }
        if others.isSaved {
            others.clear()
            let refreshed = await refresh()
            guard await api.accountScopeIsCurrent(scope) else { return }
            if refreshed, let current = sessions.value {
                // A confirmed historical receipt does not prove that every device is still signed out.
                notice = current.contains(where: { !$0.isCurrent }) ? .othersStillListed : .othersSignedOut
            } else if sessions.problem?.affectsAccount != true {
                notice = .othersUnverified
            }
        } else if let problem = others.problem, problem.affectsAccount {
            _ = await refresh()
        }
    }
}
