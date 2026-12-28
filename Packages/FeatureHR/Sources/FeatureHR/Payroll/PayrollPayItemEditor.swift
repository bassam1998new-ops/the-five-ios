import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollPayItemEditor: View {
    let mode: PayItemEditor
    let personName: String
    let snapshot: PayrollPayItems
    let model: PayrollPayItemsModel
    let copy: PayrollCopy
    @Environment(\.dismiss) private var dismiss
    @State private var kind: PayItemKind
    @State private var label: String
    @State private var amount: String
    @State private var count = 1

    init(
        mode: PayItemEditor,
        personName: String,
        snapshot: PayrollPayItems,
        model: PayrollPayItemsModel,
        copy: PayrollCopy
    ) {
        self.mode = mode
        self.personName = personName
        self.snapshot = snapshot
        self.model = model
        self.copy = copy
        _kind = State(initialValue: mode.item?.kind ?? .bonus)
        _label = State(initialValue: mode.item?.label ?? "")
        _amount = State(initialValue: mode.item.map { PayAmountInput.text($0.minor) } ?? "")
    }

    private var change: PayItemChange? {
        if case let .remove(item) = mode {
            return .remove(id: item.id)
        }
        guard let minor = PayAmountInput.minor(amount) else { return nil }
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if case let .edit(item) = mode {
            return .edit(id: item.id, label: kind == .loan ? nil : name, minor: minor)
        }
        return .add(kind: kind, label: name, minor: minor, installments: kind == .loan ? count : nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.review != nil {
                    review
                } else if case .remove = mode {
                    review
                } else {
                    fields
                }
                if model.review != nil {
                    Button(copy("items.confirm"), role: isRemoval ? .destructive : nil) {
                        Task {
                            await model.confirm()
                            if model.review == nil {
                                dismiss()
                            }
                        }
                    }.disabled(model.busy).accessibilityIdentifier("payroll-pay-items-confirm")
                } else {
                    Button(copy("items.review")) {
                        if let change {
                            model.ask(change)
                        }
                    }
                    .disabled(change.map(snapshot.allows) != true || !model.canOffer)
                    .accessibilityIdentifier("payroll-pay-items-review")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .privacySensitive()
            .navigationTitle(copy(model.review == nil ? "items.title" : "items.review"))
            .interactiveDismissDisabled(model.busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("items.cancel")) { model.cancel(); dismiss() }.disabled(model.busy)
                        .accessibilityIdentifier("payroll-pay-items-cancel")
                }
            }
        }
    }

    private var isRemoval: Bool {
        if case .remove = mode {
            true
        } else {
            false
        }
    }

    @ViewBuilder private var fields: some View {
        if case .add = mode {
            Picker(copy("items.type"), selection: $kind) {
                ForEach(PayItemKind.creatable, id: \.self) { value in
                    Text(copy("items.kind." + value.rawValue)).tag(value)
                }
            }
            .accessibilityIdentifier("payroll-pay-items-kind")
        }
        if mode.item == nil || kind != .loan {
            TextField(copy("items.label"), text: $label).accessibilityIdentifier("payroll-pay-items-label")
        }
        TextField(
            copy(kind == .loan && mode.item != nil ? "items.installment" : "items.amount") + " (" + snapshot
                .currency + ")",
            text: $amount
        )
        #if os(iOS)
        .keyboardType(.decimalPad)
        #endif
        .accessibilityIdentifier("payroll-pay-items-amount")
        if kind == .loan, mode.item == nil {
            Stepper(copy.format("items.installments", copy.number(count)), value: $count, in: 1 ... 120)
        } else if kind == .loan {
            Text(copy("items.skip"))
        }
        if !amount.isEmpty, change.map(snapshot.allows) != true {
            Text(copy(kind == .loan && mode.item != nil ? "items.loan.validation" : "items.validation")).font(.footnote)
        }
    }

    private var review: some View {
        Section(copy(isRemoval ? "items.remove" : "items.review")) {
            FinanceFact(label: copy("items.person"), value: personName)
            Text(copy("items.kind." + kind.rawValue))
            if !label.isEmpty {
                Text(label)
            }
            FinanceFact(label: copy("items.period"), value: copy.month(snapshot.period))
            if let minor = PayAmountInput.minor(amount) {
                AmountRow(label: copy(kind == .loan && mode.item != nil ? "items.installment" : "items.amount"),
                          amount: Decimal(minor) / 100, currency: snapshot.currency, copy: copy.amounts)
            }
            if kind == .loan, mode.item == nil {
                Text(copy.format("items.installments", copy.number(count)))
            }
            Text(copy(isRemoval ? "items.removeNotice" : "items.confirmNotice"))
        }
    }
}
