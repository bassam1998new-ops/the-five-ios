import CoreNetwork
import Foundation
import Observation

/// One run: what it holds, and the steps that can be taken on it.
@MainActor
@Observable
final class PayrollRunModel {
    /// Why a step the person agreed to did not leave the device.
    enum Stop: Equatable {
        case changed
        case notSent
        case checkFailed
    }

    let context: HRFeatureContext
    let id: UUID
    let detail = LiveLoad<PayrollRunDetail>()
    let delivery = LiveLoad<PayrollDelivery>()
    var search = ""
    /// The step waiting for the person's confirmation.
    var asking: PayrollAction?
    private(set) var stop: Stop?
    private(set) var isChecking = false
    /// A check found the run as it was before the lost calculation.
    private(set) var isCalculationUnchanged = false
    /// A check found new figures.
    private(set) var isCalculationFound = false
    var exportURL: URL?
    private(set) var exportProblem: APIProblem?
    private(set) var isExporting = false
    @ObservationIgnored private var exportTicket = 0
    @ObservationIgnored private var asked: Int?
    @ObservationIgnored let session: PayrollSession

    init(context: HRFeatureContext, id: UUID) {
        self.context = context
        self.id = id
        session = PayrollSession.of(context)
    }

    var write: PayrollSession.ActionWrite {
        session.action(on: id)
    }

    var calculation: PayrollSession.CalculationWrite {
        session.calculation(on: id)
    }

    var isBusy: Bool {
        isChecking || write.isSending || calculation.isSending
    }

    /// Only a draft is calculated, and not while anything else on it waits for its answer.
    var mayCalculate: Bool {
        detail.value?.status == .draft && write.unconfirmedDraft == nil && calculation.unconfirmedDraft == nil
    }

    /// Nothing new is offered while an earlier step still waits for its answer.
    var actions: [PayrollAction] {
        guard let run = detail.value, write.unconfirmedDraft == nil, calculation.unconfirmedDraft == nil
        else { return [] }
        return PayrollAction.allowed(for: run.status)
    }

    var lines: [PayrollLine] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (detail.value?.lines ?? []).filter { line in
            text.isEmpty || [line.name, line.code, line.jobTitle, line.branch]
                .contains { $0?.localizedStandardContains(text) == true }
        }
    }

    func line(_ id: UUID) -> PayrollLine? {
        detail.value?.lines.first { $0.id == id }
    }

    func load() async {
        await reloadDetail()
        guard detail.value != nil else { return }
        let problem = await delivery.load { await context.api.payrollDelivery(context.scope, id: id) }
        await note(problem)
    }

    func ask(_ action: PayrollAction) {
        guard let run = detail.value, !isBusy, actions.contains(action) else { return }
        stop = nil
        asked = Self.fingerprint(run)
        calculation.clear()
        write.clear()
        asking = action
    }

    /// Reads the run once more, and sends only when it is still what the person agreed to.
    func confirm() async {
        guard let action = asking, let asked, !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        asking = nil
        switch await context.api.payrollRun(context.scope, id: id) {
        case let .failure(problem):
            stop = .notSent
            await note(problem)
        case let .success(run):
            detail.replace(run)
            guard Self.fingerprint(run) == asked else {
                stop = .changed
                return
            }
            // The same run may have been acted on from another page meanwhile.
            guard !write.isSending, write.unconfirmedDraft == nil else { return }
            // A refused earlier send must not answer for this one, so it gets a new key.
            write.retire()
            await write.send(PayrollStep(
                runID: id, action: action, seen: asked, calculation: run.calculationVersion
            ))
            await settle()
        }
    }

    /// The same request with the same key. When the run has not moved but its figures have, the
    /// request is dropped, so figures nobody agreed to are never approved.
    func check() async {
        guard let step = write.unconfirmedDraft, !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        stop = nil
        switch await context.api.payrollRun(context.scope, id: id) {
        case let .failure(problem):
            stop = .checkFailed
            await note(problem)
        case let .success(run):
            detail.replace(run)
            if PayrollAction.allowed(for: run.status).contains(step.action), Self.fingerprint(run) != step.seen {
                write.retire()
                stop = .changed
                return
            }
            await write.retry()
            await settle()
        }
    }

    // MARK: Calculate

    func calculate() async {
        guard let run = detail.value, mayCalculate, !isBusy else { return }
        stop = nil
        isCalculationUnchanged = false
        isCalculationFound = false
        write.clear()
        calculation.retire()
        await calculation.send(PayrollCalculation(runID: id, calculation: run.calculationVersion))
        await settleCalculation()
    }

    /// After a lost answer the run is opened and looked at. Nothing is sent.
    func checkCalculation() async {
        guard let draft = calculation.unconfirmedDraft, !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        stop = nil
        switch await context.api.payrollRun(context.scope, id: id) {
        case let .failure(problem):
            stop = .checkFailed
            await note(problem)
        case let .success(run):
            detail.replace(run)
            if run.status != .draft {
                calculation.retire()
                stop = .changed
            } else if run.calculationVersion != draft.calculation {
                calculation.retire()
                isCalculationFound = true
            } else {
                isCalculationUnchanged = true
            }
        }
    }

    /// The person saw unchanged figures and asks again. The same key keeps it to one calculation.
    func calculateAgain() async {
        guard isCalculationUnchanged, calculation.unconfirmedDraft != nil, !isBusy else { return }
        isCalculationUnchanged = false
        await calculation.retry()
        await settleCalculation()
    }

    private func settleCalculation() async {
        let problem = calculation.problem
        // A lost answer also reads the run, so what was saved shows. The check is still the person's.
        await load()
        context.noteEmployeeProblem(problem)
    }

    func export() async {
        guard let run = detail.value, !isExporting else { return }
        removeExport()
        let ticket = exportTicket
        isExporting = true
        defer { isExporting = false }
        let result = await context.api.payrollCSV(context.scope, id: id)
        guard ticket == exportTicket else { return }
        switch result {
        case let .success(data):
            do {
                exportURL = try PayrollExportFile.write(data, period: run.period)
            } catch {
                exportProblem = APIProblem(.unreachable)
            }
        case let .failure(problem):
            exportProblem = problem
            await note(problem)
        }
    }

    func removeExport() {
        exportTicket += 1
        exportURL = nil
        exportProblem = nil
        PayrollExportFile.remove()
    }

    private static func fingerprint(_ run: PayrollRunDetail) -> Int {
        var hasher = Hasher()
        hasher.combine(run.period)
        hasher.combine(run.status)
        hasher.combine(run.currency)
        hasher.combine(run.calculationVersion)
        hasher.combine(run.people)
        hasher.combine(run.totals)
        return hasher.finalize()
    }

    private func settle() async {
        let problem = write.problem
        switch write.phase {
        case .confirmed, .savedEarlier, .refused:
            await load()
        default:
            break
        }
        // A refusal to approve is about this step, not about the page. The reload above decides that.
        context.noteEmployeeProblem(problem)
    }

    private func reloadDetail() async {
        let problem = await detail.load { await context.api.payrollRun(context.scope, id: id) }
        await note(problem)
    }

    private func note(_ problem: APIProblem?) async {
        guard context.payrollProblem(problem), let problem else { return }
        session.retire()
        asking = nil
        removeExport()
        await detail.load(fresh: true) { .failure(problem) }
        await delivery.load(fresh: true) { .failure(problem) }
    }
}
