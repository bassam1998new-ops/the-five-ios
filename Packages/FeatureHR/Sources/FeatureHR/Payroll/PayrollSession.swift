import CoreAuth
import CoreNetwork
import Foundation

struct PayrollStep: Equatable, Sendable {
    let runID: UUID
    let action: PayrollAction
    /// Stands for the figures the person agreed to, without keeping any of them.
    let seen: Int
    let calculation: Int?
}

/// Work the website does on a whole run: calculating a draft, or putting a run back to draft.
struct PayrollRunChange: Equatable, Sendable {
    enum Kind: String, Sendable {
        case calculate
        case reopen
    }

    let kind: Kind
    let runID: UUID
    /// The run as it was when the person asked.
    let status: PayrollStatus
    let calculation: Int?

    func isDone(in run: PayrollRunDetail) -> Bool {
        switch kind {
        case .calculate: run.status == .draft && run.calculationVersion != calculation
        case .reopen: run.status == .draft
        }
    }
}

struct PayrollNewRun: Equatable, Sendable {
    let period: String
    let currency: String
}

/// Payroll changes waiting for their answer. They outlive one page, so leaving a run and coming back
/// still offers only the check, never a second send. Nothing here holds an amount.
@MainActor
final class PayrollSession {
    typealias ActionWrite = SafeWrite<PayrollStep, PayrollActionReceipt>
    typealias ChangeWrite = SafeWrite<PayrollRunChange, Bool>

    /// One per signed-in scope. Another account or workspace never sees these.
    private static var sessions: [SessionScope: PayrollSession] = [:]

    static func of(_ context: HRFeatureContext) -> PayrollSession {
        if let session = sessions[context.scope] {
            return session
        }
        let session = PayrollSession(api: context.api, scope: context.scope)
        sessions[context.scope] = session
        return session
    }

    private let api: LiveAPI
    private let scope: SessionScope
    private var actions: [UUID: ActionWrite] = [:]
    private var changes: [UUID: ChangeWrite] = [:]
    /// What was last sent for a run. Its answer does not say.
    private(set) var changeKinds: [UUID: PayrollRunChange.Kind] = [:]
    private var payItemWrites: [PayItemSubject: SafeWrite<PayItemIntent, Int>] = [:]

    func payItemWrite(for subject: PayItemSubject) -> SafeWrite<PayItemIntent, Int> {
        if let existing = payItemWrites[subject] {
            return existing
        }
        let write = SafeWrite<PayItemIntent, Int> { [api, scope] intent, key in
            guard intent.subject == subject else { return .failure(APIProblem(.invalid)) }
            return await api.changePayItem(scope, key: key, intent)
        }
        payItemWrites[subject] = write
        return write
    }

    let create: SafeWrite<PayrollNewRun, PayrollRunReceipt>
    let settings: SafeWrite<PayrollSettingsChange, Bool>

    private init(api: LiveAPI, scope: SessionScope) {
        self.api = api
        self.scope = scope
        create = SafeWrite { draft, key in
            await api.createPayrollRun(scope, key: key, period: draft.period, currency: draft.currency)
        }
        settings = SafeWrite { change, key in await api.updatePayrollSettings(scope, key: key, change) }
    }

    func action(on runID: UUID) -> ActionWrite {
        if let write = actions[runID] {
            return write
        }
        let write = ActionWrite { [api, scope] step, key in
            await api.performPayrollAction(
                scope, key: key, id: step.runID, step.action, calculation: step.calculation
            )
        }
        actions[runID] = write
        return write
    }

    func change(on runID: UUID) -> ChangeWrite {
        if let write = changes[runID] {
            return write
        }
        let write = ChangeWrite { [weak self, api, scope] draft, key in
            self?.changeKinds[draft.runID] = draft.kind
            let result = switch draft.kind {
            case .calculate: await api.calculatePayrollRun(scope, key: key, id: draft.runID)
            case .reopen: await api.reopenPayrollRun(scope, key: key, id: draft.runID)
            }
            return result.map { _ in true }
        }
        changes[runID] = write
        return write
    }

    /// Access was lost: nothing about an earlier change may be shown again.
    func retire() {
        payItemWrites.values.forEach { $0.retire() }
        payItemWrites = [:]
        actions.values.forEach { $0.retire() }
        actions = [:]
        changes.values.forEach { $0.retire() }
        changes = [:]
        changeKinds = [:]
        create.retire()
        settings.retire()
    }
}

extension HRFeatureContext {
    /// Reports what the shell must know. True when pay on screen must be cleared now.
    @discardableResult
    func payrollProblem(_ problem: APIProblem?) -> Bool {
        noteEmployeeProblem(problem)
        guard let problem else { return false }
        return [.denied, .signedOut, .notAvailable].contains(problem.kind)
    }
}
