import CoreNetwork
import DesignSystem
import SwiftUI

/// The steps the run's state allows, and what happened to the last one.
struct PayrollStepSection: View {
    let model: PayrollRunModel
    let copy: PayrollCopy

    var body: some View {
        if hasContent {
            Section(copy("actions.title")) {
                ForEach(model.actions, id: \.self) { action in
                    Button(copy("action.\(action.rawValue)"), role: action == .cancel ? .destructive : nil) {
                        model.ask(action)
                    }
                    .disabled(model.isBusy)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("payroll-action-\(action.rawValue)")
                }
                if model.isBusy {
                    ProgressView()
                }
                stopped
                outcome
            }
        }
    }

    private var hasContent: Bool {
        if case .idle = model.write.phase {
            return !model.actions.isEmpty || model.stop != nil || model.isBusy
        }
        return true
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
            Text(problem.message ?? LiveCopy.title(problem, language: copy.language))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.destructive)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("write-refused")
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("cancel")) { model.asking = nil }
                        .accessibilityIdentifier("payroll-confirm-back")
                }
            }
        }
    }
}
