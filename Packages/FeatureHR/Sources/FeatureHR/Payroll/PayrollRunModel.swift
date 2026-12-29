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
    /// A check found the run as it was before the lost change.
    private(set) var isChangeMissing = false
    /// A fresh read found the requested current state; it is not a reconstructed operation receipt.
    private(set) var isChangeFound = false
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
        session.follow { [weak self] in self?.retireDisplay() }
    }

    var admitted: Bool {
        session.isCurrent && context.has(.payroll)
    }

    var write: PayrollSession.ActionWrite {
        session.action(on: id)
    }

    var change: PayrollSession.ChangeWrite {
        session.change(on: id)
    }

    var changeKind: PayrollRunChange.Kind {
        session.changeKinds[id] ?? .calculate
    }

    var isBusy: Bool {
        isChecking || write.isSending || change.isSending
    }

    /// Nothing new is offered while an earlier step or change still waits for its answer.
    private var isSettled: Bool {
        write.unconfirmedDraft == nil && change.unconfirmedDraft == nil
    }

    var calculationResultIsCurrent: Bool {
        admitted && detail.problem == nil && detail.value?.status == .draft
            && detail.value?.hasCurrentCalculation == true
    }

    var mayCalculate: Bool {
        admitted && context.has(.payrollCalculate) && detail.value?.status == .draft && isSettled
    }

    var mayReopen: Bool {
        admitted && context.has(.payrollReopen) && [.reviewed, .approved].contains(detail.value?.status)
            && isSettled
    }

    var actions: [PayrollAction] {
        guard admitted, let run = detail.value, isSettled else { return [] }
        return PayrollAction.allowed(for: run.status)
    }

    var lines: [PayrollLine] {
        guard admitted else { return [] }
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (detail.value?.lines ?? []).filter { line in
            text.isEmpty || [line.name, line.code, line.jobTitle, line.branch]
                .contains { $0?.localizedStandardContains(text) == true }
        }
    }

    func line(_ id: UUID) -> PayrollLine? {
        admitted ? detail.value?.lines.first { $0.id == id } : nil
    }

    func load() async {
        guard admitted else { return }
        delivery.retire()
        await reloadDetail()
        guard admitted, detail.value != nil, detail.problem == nil else { return }
        let problem = await delivery.load(fresh: true) { await session.read.delivery(id: id) }
        guard admitted, !Task.isCancelled else { return }
        await note(problem)
    }

    /// Refresh the run's authoritative roster before showing its delivery snapshot.
    /// The delivery endpoint can return only part of a large run.
    func refreshDelivery() async {
        guard admitted else { return }
        delivery.retire()
        let runProblem = await detail.load(fresh: true) { await session.read.run(id: id) }
        guard admitted, !Task.isCancelled else { return }
        await note(runProblem)
        guard admitted, detail.value != nil, detail.problem == nil else {
            await delivery.load(fresh: true) { .failure(detail.problem ?? APIProblem(.unreachable)) }
            return
        }
        let problem = await delivery.load(fresh: true) {
            await session.read.delivery(id: id)
        }
        guard admitted, !Task.isCancelled else { return }
        await note(problem)
    }

    func ask(_ action: PayrollAction) {
        guard admitted, let run = detail.value, !isBusy, actions.contains(action) else { return }
        stop = nil
        asked = Self.fingerprint(run)
        change.clear()
        write.clear()
        asking = action
    }

    /// Reads the run once more, and sends only when it is still what the person agreed to.
    func confirm() async {
        guard admitted, let action = asking, let asked, !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        asking = nil
        let result = await session.read.run(id: id)
        guard admitted, !Task.isCancelled else { return }
        switch result {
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
        guard admitted, let step = write.unconfirmedDraft, !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        stop = nil
        let result = await session.read.run(id: id)
        guard admitted, !Task.isCancelled else { return }
        switch result {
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

    func export() async {
        guard admitted, let run = detail.value, detail.problem == nil, !isExporting else { return }
        removeExport()
        let ticket = exportTicket
        isExporting = true
        defer { isExporting = false }
        let result = await session.read.csv(id: id) { [weak self] in
            guard let self else { return false }
            return admitted && ticket == exportTicket && detail.problem == nil && detail.value == run
        }
        guard admitted, !Task.isCancelled, ticket == exportTicket, detail.value == run else { return }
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
        if let exportURL {
            PayrollExportFile.remove(file: exportURL)
        }
        exportURL = nil
        exportProblem = nil
    }

    private static func fingerprint(_ run: PayrollRunDetail) -> Int {
        var hasher = Hasher()
        hasher.combine(run.period)
        hasher.combine(run.status)
        hasher.combine(run.currency)
        hasher.combine(run.inputVersion)
        hasher.combine(run.calculationVersion)
        hasher.combine(run.calculationState)
        hasher.combine(run.calculatedAt)
        hasher.combine(run.people)
        hasher.combine(run.totals)
        // Equal aggregate totals can hide changed individual lines.
        for line in run.lines.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            hasher.combine(line.id)
            hasher.combine(line.employeeID)
            hasher.combine(line.amounts)
        }
        return hasher.finalize()
    }

    private func settle() async {
        guard admitted, !Task.isCancelled else { return }
        let problem = write.problem
        switch write.phase {
        case .confirmed, .savedEarlier, .refused:
            await load()
        default:
            break
        }
        // A refusal to approve is about this step, not about the page. The reload above decides that.
        context.noteBusinessProblem(problem)
    }

    private func reloadDetail() async {
        guard admitted else { return }
        let problem = await detail.load(fresh: true) { await session.read.run(id: id) }
        guard admitted, !Task.isCancelled else { return }
        await note(problem)
    }

    private func retireDisplay() {
        detail.retire(APIProblem(.notAvailable))
        delivery.retire(APIProblem(.notAvailable))
        asking = nil
        asked = nil
        search = ""
        stop = nil
        isChecking = false
        isChangeMissing = false
        isChangeFound = false
        isExporting = false
        removeExport()
    }

    private func note(_ problem: APIProblem?) async {
        guard let problem else { return }
        if context.payrollProblem(problem) {
            session.retire()
            detail.retire(problem)
            delivery.retire(problem)
        } else if problem.kind == .notFound {
            // One missing run isn't a change to the workspace's payroll entitlement.
            write.retire()
            change.retire()
            retireDisplay()
            detail.retire(problem)
            delivery.retire(problem)
        }
    }
}

extension PayrollRunModel {
    // MARK: Calculate and reopen

    func calculate() async {
        if mayCalculate {
            await start(.calculate)
        }
    }

    func reopen() async {
        if mayReopen {
            await start(.reopen)
        }
    }

    private func start(_ kind: PayrollRunChange.Kind) async {
        guard admitted, let run = detail.value, !isBusy else { return }
        stop = nil
        isChangeMissing = false
        isChangeFound = false
        write.clear()
        change.retire()
        await change.send(PayrollRunChange(
            kind: kind, runID: id, status: run.status, calculation: run.calculationVersion,
            inputVersion: run.inputVersion, calculationState: run.calculationState, calculatedAt: run.calculatedAt
        ))
        await settleChange()
    }

    /// After a lost answer the run is opened and looked at. Nothing is sent.
    func checkChange() async {
        guard admitted, let draft = change.unconfirmedDraft, !isBusy else { return }
        isChecking = true
        defer { isChecking = false }
        stop = nil
        isChangeMissing = false
        let result = await session.read.run(id: id)
        guard admitted, !Task.isCancelled else { return }
        switch result {
        case let .failure(problem):
            stop = .checkFailed
            await note(problem)
        case let .success(run):
            detail.replace(run)
            if draft.isDone(in: run) {
                change.retire()
                isChangeFound = true
            } else if run.status != draft.status {
                change.retire()
                stop = .changed
            } else if draft.isUnchanged(in: run) {
                isChangeMissing = true
            }
            // If inputs or calculation state changed while no valid calculation is visible,
            // keep the original unresolved key and the check-only state. No "unchanged" resend.
        }
    }

    /// The person saw an unchanged run and asks again. The same key keeps it to one change.
    func sendChangeAgain() async {
        guard admitted, isChangeMissing, let draft = change.unconfirmedDraft, !isBusy else { return }
        isChangeMissing = false
        guard let run = detail.value, detail.problem == nil, draft.isUnchanged(in: run) else { return }
        await change.retry()
        await settleChange()
    }

    private func settleChange() async {
        guard admitted, !Task.isCancelled else { return }
        let problem = change.problem
        // A lost answer also reads the run, so what was saved shows. The check is still the person's.
        await load()
        context.noteBusinessProblem(problem)
    }
}
