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

/// One wish to calculate a run whose figures are at `calculation`.
struct PayrollCalculation: Equatable, Sendable {
    let runID: UUID
    let calculation: Int?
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
    typealias CalculationWrite = SafeWrite<PayrollCalculation, Bool>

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
    private var calculations: [UUID: CalculationWrite] = [:]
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

    func calculation(on runID: UUID) -> CalculationWrite {
        if let write = calculations[runID] {
            return write
        }
        let write = CalculationWrite { [api, scope] draft, key in
            await api.calculatePayrollRun(scope, key: key, id: draft.runID).map { _ in true }
        }
        calculations[runID] = write
        return write
    }

    /// Access was lost: nothing about an earlier change may be shown again.
    func retire() {
        actions.values.forEach { $0.retire() }
        actions = [:]
        calculations.values.forEach { $0.retire() }
        calculations = [:]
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
