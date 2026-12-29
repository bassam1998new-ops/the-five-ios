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
    let inputVersion: Int
    let calculationState: String
    let calculatedAt: Date?

    func isDone(in run: PayrollRunDetail) -> Bool {
        guard run.id == runID else { return false }
        switch kind {
        case .calculate:
            guard run.status == .draft, run.hasCurrentCalculation,
                  run.inputVersion >= inputVersion, let currentVersion = run.calculationVersion,
                  calculation.map({ currentVersion >= $0 }) ?? true else { return false }
            // Recalculating unchanged inputs can keep the same version. Accept only new valid
            // version evidence or a genuinely advancing calculation timestamp.
            let newerVersion = calculation.map { currentVersion > $0 } ?? true
            let newerTime = run.calculatedAt.map { current in
                calculatedAt.map { current > $0 } ?? true
            } ?? false
            return newerVersion || newerTime
        case .reopen:
            return run.status == .draft
        }
    }

    func isUnchanged(in run: PayrollRunDetail) -> Bool {
        run.id == runID && run.status == status && run.inputVersion == inputVersion
            && run.calculationVersion == calculation && run.calculationState == calculationState
            && run.calculatedAt == calculatedAt
    }
}

struct PayrollNewRun: Equatable, Sendable {
    let period: String
    let currency: String
}

/// Local lifetime of original payroll commands. No account or feature can resurrect a retired write.
@MainActor
private final class PayrollSessionFence {
    var active = true
}

/// Payroll changes waiting for their answer. They outlive nested pages within one admitted lease;
/// leaving that lease clears the original drafts, including pay-item amounts.
@MainActor
final class PayrollSession {
    typealias ActionWrite = SafeWrite<PayrollStep, PayrollActionReceipt>
    typealias ChangeWrite = SafeWrite<PayrollRunChange, Bool>

    private static var sessions: [SessionScope: PayrollSession] = [:]

    static func of(_ context: HRFeatureContext) -> PayrollSession {
        // A stale view initialization cannot retire a replacement session in the same scope.
        guard context.has(.payroll) else {
            let refused = PayrollSession(context: context)
            refused.retire()
            return refused
        }
        if let session = sessions[context.scope], session.context.isCurrent(), context.isCurrent() {
            return session
        }
        sessions.removeValue(forKey: context.scope)?.retire()
        let session = PayrollSession(context: context)
        let scope = context.scope
        sessions[scope] = session
        context.onRetirement { [weak session] in
            guard let session else { return }
            session.retire()
            if Self.sessions[scope] === session {
                Self.sessions.removeValue(forKey: scope)
            }
        }
        return session
    }

    private let context: HRFeatureContext
    private let fence: PayrollSessionFence
    let read: PayrollPageAccess
    let names: PayrollPageAccess
    private let calculations: PayrollPageAccess
    private let reopening: PayrollPageAccess
    private let payItems: PayrollPageAccess
    private var actions: [UUID: ActionWrite] = [:]
    private var changes: [UUID: ChangeWrite] = [:]
    /// What was last sent for a run. Its answer does not say.
    private(set) var changeKinds: [UUID: PayrollRunChange.Kind] = [:]
    private var payItemWrites: [PayItemSubject: SafeWrite<PayItemIntent, Int>] = [:]
    private var callbacks: [@MainActor () -> Void] = []

    var isCurrent: Bool {
        fence.active && context.has(.payroll)
    }

    func follow(_ action: @escaping @MainActor () -> Void) {
        if isCurrent {
            callbacks.append(action)
        } else {
            action()
        }
    }

    func readPayItems(_ subject: PayItemSubject) async -> Result<PayrollPayItems, APIProblem> {
        await payItems.payItems(subject)
    }

    func payItemWrite(for subject: PayItemSubject) -> SafeWrite<PayItemIntent, Int> {
        if let existing = payItemWrites[subject] {
            return existing
        }
        let write = SafeWrite<PayItemIntent, Int> { [payItems] intent, key in
            guard intent.subject == subject else { return .failure(APIProblem(.invalid)) }
            return await payItems.changePayItem(key: key, intent)
        }
        if isCurrent {
            payItemWrites[subject] = write
        }
        return write
    }

    let create: SafeWrite<PayrollNewRun, PayrollRunReceipt>
    let settings: SafeWrite<PayrollSettingsChange, Bool>

    private init(context: HRFeatureContext) {
        self.context = context
        let fence = PayrollSessionFence()
        self.fence = fence
        let admitted = context.api.payrollPageAccess(context.scope) {
            fence.active && context.has(.payroll)
        }
        read = admitted
        names = context.api.payrollPageAccess(context.scope) {
            fence.active && context.has(.payroll) && context.can(.management(.people))
        }
        calculations = context.api.payrollPageAccess(context.scope) {
            fence.active && context.has(.payroll) && context.has(.payrollCalculate)
        }
        reopening = context.api.payrollPageAccess(context.scope) {
            fence.active && context.has(.payroll) && context.has(.payrollReopen)
        }
        payItems = context.api.payrollPageAccess(context.scope) {
            fence.active && context.has(.payroll) && context.space == .management
                && (context.can(.management(.payrollOverview)) || context.can(.management(.payrollRuns))
                    || context.can(.management(.payrollHistory)))
        }
        create = SafeWrite { draft, key in
            await admitted.create(key: key, period: draft.period, currency: draft.currency)
        }
        settings = SafeWrite { change, key in await admitted.updateSettings(key: key, change) }
    }

    func action(on runID: UUID) -> ActionWrite {
        if let write = actions[runID] {
            return write
        }
        let write = ActionWrite { [read] step, key in
            guard step.runID == runID else { return .failure(APIProblem(.invalid)) }
            return await read.action(key: key, id: step.runID, step.action, calculation: step.calculation)
        }
        if isCurrent {
            actions[runID] = write
        }
        return write
    }

    func change(on runID: UUID) -> ChangeWrite {
        if let write = changes[runID] {
            return write
        }
        let write = ChangeWrite { [weak self, calculations, reopening] draft, key in
            guard draft.runID == runID, self?.isCurrent == true else { return .failure(APIProblem(.notAvailable)) }
            self?.changeKinds[draft.runID] = draft.kind
            let result = switch draft.kind {
            case .calculate: await calculations.calculate(key: key, id: draft.runID)
            case .reopen: await reopening.reopen(key: key, id: draft.runID)
            }
            return result.map { _ in true }
        }
        if isCurrent {
            changes[runID] = write
        }
        return write
    }

    /// Access ended: clear sensitive drafts and every page attached to this original session.
    func retire() {
        guard fence.active else { return }
        fence.active = false
        payItemWrites.values.forEach { $0.retire() }
        payItemWrites = [:]
        actions.values.forEach { $0.retire() }
        actions = [:]
        changes.values.forEach { $0.retire() }
        changes = [:]
        changeKinds = [:]
        create.retire()
        settings.retire()
        let actions = callbacks
        callbacks = []
        actions.forEach { $0() }
    }
}

extension HRFeatureContext {
    /// Reports what the shell must know. True when pay on screen must be cleared now.
    @discardableResult
    func payrollProblem(_ problem: APIProblem?) -> Bool {
        noteBusinessProblem(problem)
        guard let problem else { return false }
        return [.denied, .signedOut, .notAvailable, .updateRequired].contains(problem.kind)
    }
}
