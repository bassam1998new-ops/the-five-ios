import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollAmountRows: View {
    let amounts: PayrollAmounts
    let currency: String
    let copy: PayrollCopy

    var body: some View {
        row("amount.gross", amounts.gross)
        row("amount.incomeTax", amounts.incomeTax)
        row("amount.employeeInsurance", amounts.employeeInsurance)
        row("amount.martyrs", amounts.martyrsFund)
        row("amount.deductions", amounts.totalDeductions)
        row("amount.net", amounts.net)
        row("amount.employerInsurance", amounts.employerInsurance)
        row("amount.employerCost", amounts.employerCost)
    }

    private func row(_ key: String, _ amount: Decimal) -> some View {
        AmountRow(label: copy(key), amount: amount, currency: currency, copy: copy.amounts)
    }
}

struct PayrollRowsSection: View {
    let model: PayrollRunModel
    let copy: PayrollCopy
    let open: (UUID) -> Void

    var body: some View {
        Section(copy("run.rows")) {
            if let run = model.detail.value {
                if run.lines.isEmpty {
                    EmployeeNote(text: copy("run.noRows"))
                        .accessibilityIdentifier("payroll-no-rows")
                } else if model.lines.isEmpty {
                    EmployeeNote(text: copy("run.noMatch"))
                }
                ForEach(model.lines) { line in
                    row(line, currency: run.currency)
                }
            }
        }
    }

    private func row(_ line: PayrollLine, currency: String) -> some View {
        Button {
            open(line.id)
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(line.name ?? copy("name.unknown"))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                if let code = line.code {
                    Text(FiveLocalization.isolateLTR(code))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                AmountRow(label: copy("amount.net"), amount: line.amounts.net, currency: currency, copy: copy.amounts)
            }
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("payroll-line")
    }
}

/// One person's full pay in this run, as the server worked it out.
struct PayrollPersonView: View {
    let model: PayrollRunModel
    let lineID: UUID
    let copy: PayrollCopy

    var body: some View {
        List {
            if let line = model.line(lineID), let run = model.detail.value {
                Section {
                    fact("person.code", line.code)
                    fact("person.title", line.jobTitle)
                    fact("person.branch", line.branch)
                    fact("person.method", line.method.map(copy.method))
                    fact("person.note", line.note)
                }
                Section {
                    PayrollAmountRows(amounts: line.amounts, currency: run.currency, copy: copy)
                }
                Section {
                    NavigationLink {
                        PayrollPayItemsPage(context: model.context, personName: line.name ?? copy("name.unknown"),
                                            subject: PayItemSubject(run: run.id, employee: line.employeeID))
                    } label: {
                        Label(copy("items.title"), systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("payroll-pay-items-open")
                }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(model.line(lineID).map { $0.name ?? copy("name.unknown") } ?? "")
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .accessibilityIdentifier("payroll-person")
    }

    @ViewBuilder
    private func fact(_ key: String, _ value: String?) -> some View {
        if let value {
            FinanceFact(label: copy(key), value: value)
        }
    }
}

struct PayrollDeliverySection: View {
    let model: PayrollRunModel
    let copy: PayrollCopy
    let open: () -> Void

    var body: some View {
        Section(copy("delivery.title")) {
            if let snapshot = model.currentDeliveryTriage {
                PayrollDeliveryCounts(snapshot: snapshot, copy: PayrollDeliveryCopy(language: copy.language))
            } else if model.delivery.isLoading {
                ProgressView()
            } else {
                EmployeeNote(text: PayrollDeliveryCopy(language: copy.language)("unverified"))
            }
            Button(action: open) {
                Label(PayrollDeliveryCopy(language: copy.language)("open"), systemImage: "list.bullet")
            }
            .accessibilityIdentifier("payroll-delivery-open")
        }
    }
}

struct PayrollExportSection: View {
    let model: PayrollRunModel
    let copy: PayrollCopy

    var body: some View {
        Section {
            Button(copy("export.action")) { Task { await model.export() } }
                .disabled(model.isExporting)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("payroll-export")
            if model.isExporting {
                ProgressView()
            }
            if let problem = model.exportProblem {
                EmployeeNote(text: problem.message ?? copy("export.failed"))
            }
        }
    }
}

struct PayrollShareView: View {
    let url: URL
    let copy: PayrollCopy
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                EmployeeNote(text: copy("export.body"))
                ShareLink(item: url) {
                    Label(copy("export.share"), systemImage: "square.and.arrow.up")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("payroll-share")
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("export.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("close"), action: close)
                        .accessibilityIdentifier("payroll-share-close")
                }
            }
        }
    }
}
