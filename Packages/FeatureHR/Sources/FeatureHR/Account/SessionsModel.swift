import CoreAuth
import CoreNetwork
import Foundation
import Observation

enum SessionsNotice: Equatable {
    case signedOut(name: String)
    case othersSignedOut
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

    func load() async {
        let problem = await sessions.load { await api.accountSessions(scope) }
        if let problem, problem.affectsAccount {
            report(problem)
        }
    }

    func signOut(_ session: AccountSession, name: String) async {
        guard busyID == nil, !session.isCurrent else { return }
        busyID = session.id
        notice = nil
        let result = await api.signOutSession(scope, id: session.id)
        // Whatever the answer was, the list from the server says what is signed in now.
        await load()
        busyID = nil
        switch result {
        case .success:
            notice = .signedOut(name: name)
        case let .failure(problem):
            if problem.affectsAccount {
                report(problem)
            }
            let gone = sessions.problem == nil && sessions.value?.contains { $0.id == session.id } == false
            notice = gone ? nil : .failed(message: problem.message)
        }
    }

    func signOutOthers() async {
        notice = nil
        await others.send("others")
        if others.isSaved {
            await othersConfirmed()
        }
    }

    func othersConfirmed() async {
        others.clear()
        notice = .othersSignedOut
        await load()
    }
}
