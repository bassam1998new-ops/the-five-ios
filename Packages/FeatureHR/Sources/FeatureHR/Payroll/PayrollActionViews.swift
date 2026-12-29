import CoreNetwork
import DesignSystem
import SwiftUI

/// The steps the run's state allows, and what happened to the last one.
struct PayrollStepSection: View {
    let model: PayrollRunModel
    let copy: PayrollCopy
    @State private var confirmingReopen = false

    var body: some View {
        if hasContent {
            Section(copy("actions.title")) {
                if model.mayCalculate {
                    Button(copy("action.calculate")) {
                        Task { await model.calculate() }
                    }
                    .disabled(model.isBusy)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("payroll-calculate")
                }
                ForEach(model.actions, id: \.self) { action in
                    Button(copy("action.\(action.rawValue)"), role: action == .cancel ? .destructive : nil) {
                        model.ask(action)
                    }
                    .disabled(model.isBusy)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("payroll-action-\(action.rawValue)")
                }
                if model.mayReopen {
                    reopenButton
                }
                // The run does not say whether its files are saved, so this is said every time.
                if model.actions.contains(.markPaid) {
                    EmployeeNote(text: copy("mark_paid.files"))
                        .accessibilityIdentifier("payroll-mark-paid-files")
                }
                if model.isBusy {
                    ProgressView()
                }
                stopped
                PayrollChangeNotice(model: model, copy: copy)
                outcome
            }
        }
    }

    private var hasContent: Bool {
        if case .idle = model.write.phase, case .idle = model.change.phase, !model.isChangeFound {
            return !model.actions.isEmpty || model.stop != nil || model.isBusy
        }
        return true
    }

    private var reopenButton: some View {
        Button(copy("action.reopen")) { confirmingReopen = true }
            .disabled(model.isBusy)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("payroll-reopen")
            .confirmationDialog(
                copy.format("reopen.title", model.detail.value.map { copy.month($0.period) } ?? ""),
                isPresented: $confirmingReopen, titleVisibility: .visible
            ) {
                Button(copy("action.reopen")) {
                    Task { await model.reopen() }
                }
                Button(copy("cancel"), role: .cancel) {}
            } message: {
                Text(copy("reopen.body"))
            }
    }

    @ViewBuilder
    private var stopped: some View {
        if let stop = model.stop {
            let key = switch stop {
            case .changed: "notice.changed"
            case .notSent: "notice.notSent"
            case .checkFailed: "notice.checkFailed"
            }
            EmployeeNote(text: copy(key))
                .accessibilityIdentifier("payroll-step-stopped")
        }
    }

    @ViewBuilder
    private var outcome: some View {
        switch model.write.phase {
        case .idle, .sending:
            EmptyView()
        case let .confirmed(receipt):
            Text(copy(doneKey(receipt.status)))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("payroll-step-done")
        case .savedEarlier:
            Text(LiveCopy.text("live.savedEarlier", copy.language))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("payroll-step-done")
        case let .refused(problem):
            PayrollRefusal(problem: problem, copy: copy)
        case .unconfirmed:
            unconfirmed
        }
    }

    private var unconfirmed: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(LiveCopy.text("live.unconfirmed.title", copy.language))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("write-unconfirmed")
            EmployeeNote(text: LiveCopy.text("live.unconfirmed.detail", copy.language))
            Button(LiveCopy.text("live.unconfirmed.check", copy.language)) {
                Task { await model.check() }
            }
            .disabled(model.isBusy)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("write-check")
        }
    }

    private func doneKey(_ status: PayrollStatus) -> String {
        let action = PayrollAction.allCases.first { $0.result == status } ?? .submitReview
        return "notice.done.\(action.rawValue)"
    }
}

/// States the month, the number of people and the net total before anything is sent.
struct PayrollConfirmView: View {
    let model: PayrollRunModel
    let action: PayrollAction
    let run: PayrollRunDetail
    let copy: PayrollCopy

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(copy.format("confirm.title.\(action.rawValue)", copy.month(run.period)))
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.ink)
                        .accessibilityAddTraits(.isHeader)
                    FinanceFact(label: copy("create.month"), value: copy.month(run.period))
                    FinanceFact(label: copy("run.people"), value: copy.people(run.people))
                    // Shown even while amounts are hidden: nobody should agree to a figure they cannot read.
                    FinanceFact(
                        label: copy("amount.net"),
                        value: copy.amounts.money(run.totals.net, currency: run.currency)
                    )
                    .privacySensitive()
                    EmployeeNote(text: copy("confirm.body.\(action.rawValue)"))
                }
                Section {
                    Button(copy("action.\(action.rawValue)"), role: action == .cancel ? .destructive : nil) {
                        Task { await model.confirm() }
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("payroll-confirm")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("cancel")) { model.asking = nil }
                        .accessibilityIdentifier("payroll-confirm-back")
                }
            }
        }
    }
}
