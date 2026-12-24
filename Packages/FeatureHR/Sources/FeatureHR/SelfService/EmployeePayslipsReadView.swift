import CoreNetwork
import DesignSystem
import SwiftUI

public struct EmployeePayslipsReadView: View {
    @State private var year = EmployeeReadPeriods.current(.year)
    private let model: EmployeeSelfServiceModel
    private let copy: EmployeeSelfServiceCopy

    public init(model: EmployeeSelfServiceModel, language: FiveAppLanguage) {
        self.model = model
        copy = EmployeeSelfServiceCopy(language: language)
    }

    public var body: some View {
        List {
            Section {
                EmployeeReadPeriodControl(
                    label: year, previous: copy.text("employee.payslips.previousYear"),
                    next: copy.text("employee.payslips.nextYear"),
                    canPrevious: EmployeeReadPeriods.step(year, unit: .year, by: -1) != nil,
                    canNext: EmployeeReadPeriods.step(year, unit: .year, by: 1) != nil,
                    onPrevious: { move(-1) }, onNext: { move(1) }
                )
            }
            if case let .content(window) = model.payslips, window.year == year {
                Section {
                    ForEach(window.items) { item in
                        NavigationLink {
                            EmployeePayslipReadDetailView(model: model, id: item.id, copy: copy)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(copy.month(item.period)).font(.headline)
                                Text(copy.money(item.net, currency: item.currency))
                                    .font(.title3.weight(.semibold))
                                Text(copy.payStatus(item.status)).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("employee-payslip-row")
                    }
                    EmployeeReadCoverageRow(coverage: window.coverage, copy: copy)
                }
            } else if case .content = model.payslips {
                ProgressView(copy.text("common.loading"))
            } else {
                EmployeeReadStatusRow(state: model.payslips, copy: copy, retry: reload)
            }
        }
        .navigationTitle(copy.text("employee.payslips.title"))
        .employeeReadPresentation(language: copy.language)
        .task(id: year + model.accessRevision.uuidString) { await reload() }
        .refreshable { await reload() }
    }

    private func move(_ delta: Int) {
        if let next = EmployeeReadPeriods.step(year, unit: .year, by: delta) {
            year = next
        }
    }

    private func reload() async {
        await model.loadPayslips(year: year)
    }
}

private struct EmployeePayslipReadDetailView: View {
    let model: EmployeeSelfServiceModel
    let id: UUID
    let copy: EmployeeSelfServiceCopy

    var body: some View {
        List {
            if case let .content(detail) = model.payslipDetail, detail.summary.id == id {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(copy.month(detail.summary.period)).font(.headline)
                        Text(copy.text("employee.payslips.net")).font(.subheadline).foregroundStyle(.secondary)
                        Text(copy.money(detail.summary.net, currency: detail.summary.currency))
                            .font(.title.weight(.semibold))
                            .privacySensitive()
                    }
                    .accessibilityElement(children: .combine)
                    EmployeeReadField(
                        label: copy.text("employee.read.status"),
                        value: copy.payStatus(detail.summary.status)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.payslips.issued"),
                        value: copy.instant(detail.summary.issuedAt)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.payslips.gross"),
                        value: money(detail.summary.gross, detail)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.payslips.deductions"),
                        value: money(detail.summary.deductions, detail)
                    )
                }
                lines(detail.earnings, title: "employee.payslips.earnings", detail: detail)
                lines(detail.deductions, title: "employee.payslips.deductions", detail: detail)
                if let note = detail.note {
                    Section(copy.text("employee.read.note")) { Text(note) }
                }
                if detail.summary.hasPdf == true {
                    Label(copy.text("employee.read.fileUnavailable"), systemImage: "doc")
                        .foregroundStyle(.secondary)
                }
                EmployeeReadCoverageRow(coverage: detail.coverage, copy: copy)
            } else {
                EmployeeReadStatusRow(state: model.payslipDetail, copy: copy, retry: reload)
            }
        }
        .navigationTitle(copy.text("employee.payslips.detail"))
        .employeeReadPresentation(language: copy.language)
        .task(id: model.accessRevision) { await reload() }
        .refreshable { await reload() }
    }

    @ViewBuilder
    private func lines(_ lines: [OwnPayslipLine], title: String, detail: OwnPayslipDetail) -> some View {
        if !lines.isEmpty {
            Section(copy.text(title)) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    EmployeeReadField(label: line.label, value: money(line.amount, detail))
                }
            }
        }
    }

    private func money(_ quantity: EmployeeReadQuantity, _ detail: OwnPayslipDetail) -> String {
        copy.money(quantity, currency: detail.summary.currency)
    }

    private func reload() async {
        await model.loadPayslipDetail(id: id)
    }
}
