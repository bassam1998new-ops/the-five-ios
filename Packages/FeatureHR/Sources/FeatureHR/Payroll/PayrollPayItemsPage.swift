import CoreNetwork
import DesignSystem
import SwiftUI

enum PayItemEditor: Identifiable {
    case add, edit(PayrollPayItem), remove(PayrollPayItem)

    var id: String {
        switch self {
        case .add: "add"
        case let .edit(item): "edit-" + item.id.uuidString
        case let .remove(item): "remove-" + item.id.uuidString
        }
    }

    var item: PayrollPayItem? {
        switch self {
        case .add: nil
        case let .edit(item), let .remove(item): item
        }
    }
}

struct PayrollPayItemsPage: View {
    let personName: String
    @State private var model: PayrollPayItemsModel
    @State private var editor: PayItemEditor?
    @State private var privacy = AmountPrivacy.shared
    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    init(context: HRFeatureContext, personName: String, subject: PayItemSubject) {
        self.personName = personName
        _model = State(initialValue: PayrollPayItemsModel(context: context, subject: subject))
    }

    var body: some View {
        List {
            if model.list.value == nil || model.list.problem != nil {
                LiveStateView(model.list, language: copy.language, retry: model.load) { _ in EmptyView() }
            }
            if let value = model.list.value {
                Section {
                    FinanceFact(label: copy("items.person"), value: personName)
                    FinanceFact(label: copy("items.period"), value: copy.month(value.period))
                    if let block = value.blocked {
                        Text(copy("items.block." + block.rawValue))
                    }
                    if value.needsCalculation {
                        Text(copy("items.calculate"))
                    }
                    outcome
                }
                Section(copy("items.title")) {
                    if value.items.isEmpty {
                        Text(copy("items.empty"))
                    }
                    ForEach(value.items) { item in
                        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                            Text(copy("items.kind." + item.kind.rawValue)).font(.headline)
                            if !item.label.isEmpty {
                                Text(item.label).privacySensitive()
                            }
                            AmountRow(label: copy(item.kind == .loan ? "items.installment" : "items.amount"),
                                      amount: Decimal(item.minor) / 100, currency: value.currency, copy: copy.amounts)
                            if let total = item.total {
                                amount("items.principal", total, value.currency)
                            }
                            if let remaining = item.remaining {
                                amount("items.remaining", remaining, value.currency)
                            }
                            if model.canOffer, !privacy.isHidden {
                                if item.canChange {
                                    Button(copy("items.edit")) { editor = .edit(item) }.buttonStyle(.bordered)
                                        .accessibilityIdentifier("payroll-pay-items-edit")
                                }
                                if item.canRemove {
                                    Button(copy("items.remove"), role: .destructive) { editor = .remove(item) }
                                        .buttonStyle(.bordered).accessibilityIdentifier("payroll-pay-items-remove")
                                }
                            }
                        }
                    }
                    if model.canOffer, !privacy.isHidden {
                        Button(copy("items.add")) { editor = .add }.accessibilityIdentifier("payroll-pay-items-add")
                    }
                }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("items.title"))
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: model.list.value?.version) { _, _ in editor = nil; model.cancel() }
        .onChange(of: privacy.isHidden) { _, hidden in
            if hidden {
                editor = nil
                model.cancel()
            }
        }
        .sheet(item: $editor, onDismiss: { model.cancel() }, content: { mode in
            if model.eligible, let value = model.list.value, !privacy.isHidden {
                PayrollPayItemEditor(mode: mode, personName: personName, snapshot: value, model: model, copy: copy)
            }
        })
    }

    private func amount(_ key: String, _ number: Int, _ currency: String) -> some View {
        AmountRow(label: copy(key), amount: Decimal(number) / 100, currency: currency, copy: copy.amounts)
    }

    @ViewBuilder private var outcome: some View {
        if model.changed {
            Text(copy("items.changed"))
        }
        switch model.write.phase {
        case .confirmed, .savedEarlier: Text(copy("items.saved")).accessibilityIdentifier("payroll-pay-items-saved")
        case .sending: ProgressView()
        case let .refused(problem): PayrollRefusal(problem: problem, copy: copy)
        case .unconfirmed:
            Text(copy("items.unknown"))
            if model.list.value?.blocked == nil, !privacy.isHidden {
                Button(copy("items.retry")) { Task { await model.retry() } }
                    .disabled(model.busy || model.list.problem != nil)
                    .accessibilityIdentifier("payroll-pay-items-retry")
            }
        case .idle: EmptyView()
        }
    }
}
