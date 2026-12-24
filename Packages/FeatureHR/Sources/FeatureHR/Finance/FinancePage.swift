import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

@MainActor
@Observable
final class FinanceModel {
    let context: HRFeatureContext
    let summary = LiveLoad<FinanceSummary>()

    init(context: HRFeatureContext) {
        self.context = context
    }

    func load() async {
        await context.noteEmployeeProblem(summary.load { await context.api.financeSummary(context.scope) })
    }
}

/// Read-only totals. There is nothing to buy, pay or send from here.
struct FinancePage: View {
    @State private var model: FinanceModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: FinanceModel(context: context))
    }

    private var language: FiveAppLanguage {
        model.context.language
    }

    private var amounts: PayslipsCopy {
        PayslipsCopy(language: language)
    }

    private func copy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Finance")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                LiveStateView(model.summary, language: language, retry: { await model.load() }, content: { totals($0) })
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: amounts) }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .accessibilityIdentifier("finance-page")
    }

    @ViewBuilder
    private func totals(_ summary: FinanceSummary) -> some View {
        EmployeeCard(title: copy("payroll.title")) {
            row("net", summary.net, summary)
            row("gross", summary.gross, summary)
            row("deductions", summary.deductions, summary)
            row("employerCost", summary.employerCost, summary)
        }
        EmployeeCard(title: copy("runs.title")) {
            FinanceFact(label: copy("runs.all"), value: "\(summary.payrollRuns)")
            FinanceFact(label: copy("runs.finalized"), value: "\(summary.finalizedRuns)")
            FinanceFact(
                label: copy("runs.latestPaid"),
                value: summary.latestPaidPeriod.map(amounts.month) ?? copy("runs.nonePaid")
            )
        }
        if summary.invoices > 0 {
            EmployeeCard(title: copy("invoices.title")) {
                FinanceFact(label: copy("invoices.count"), value: "\(summary.invoices)")
                row("invoices.paid", summary.paidInvoices, summary)
                row("invoices.open", summary.openInvoices, summary)
            }
        }
    }

    private func row(_ key: String, _ amount: Decimal, _ summary: FinanceSummary) -> some View {
        AmountRow(label: copy(key), amount: amount, currency: summary.currency, copy: amounts)
    }
}

/// A label and a short value, read as one by VoiceOver.
struct FinanceFact: View {
    let label: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer(minLength: CGFloat.five.space12)
                amount
            }
            VStack(alignment: .leading) {
                title
                amount
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(label)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
    }

    private var amount: some View {
        Text(value)
            .font(Font.five.rowTitle)
            .monospacedDigit()
            .foregroundStyle(Color.five.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}
