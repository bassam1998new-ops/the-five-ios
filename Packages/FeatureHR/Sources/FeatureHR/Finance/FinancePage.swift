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

    /// This month, or the last paid one while this month has no pay yet.
    func load() async {
        await context.noteEmployeeProblem(summary.load { [context] in
            let now = await context.api.financeSummary(context.scope)
            guard case let .success(month) = now, month.totals.isEmpty,
                  let paid = month.latestPaidPeriod, paid != month.period
            else { return now }
            return await context.api.financeSummary(context.scope, period: paid)
        })
    }
}

/// Read-only totals. There is nothing to buy, pay or send from here.
struct FinancePage: View {
    @State private var model: FinanceModel
    @State private var charts: ReportChartsModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: FinanceModel(context: context))
        _charts = State(initialValue: ReportChartsModel(context: context))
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
                if charts.isOffered {
                    PaidPayrollCharts(model: charts)
                }
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.grouped)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: amounts) }
        }
        .task { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("finance-page")
    }

    private func load() async {
        await model.load()
        await charts.load()
    }

    @ViewBuilder
    private func totals(_ summary: FinanceSummary) -> some View {
        EmployeeCard(title: copy("month.title")) {
            FinanceFact(label: copy("month.shown"), value: amounts.month(summary.period))
            FinanceFact(
                label: copy("runs.latestPaid"),
                value: summary.latestPaidPeriod.map(amounts.month) ?? copy("runs.nonePaid")
            )
        }
        if summary.totals.isEmpty {
            Text(copy("month.empty"))
                .font(Font.five.body)
                .foregroundStyle(Color.five.inkSecondary)
        }
        ForEach(summary.totals) { total in
            EmployeeCard(title: "\(copy("payroll.title")) (\(total.currency))") {
                row("net", total.net, total.currency)
                row("gross", total.gross, total.currency)
                row("deductions", total.deductions, total.currency)
                row("employerCost", total.employerCost, total.currency)
                FinanceFact(label: copy("payslips.count"), value: "\(total.payslips)")
            }
        }
    }

    private func row(_ key: String, _ amount: Decimal, _ currency: String) -> some View {
        AmountRow(label: copy(key), amount: amount, currency: currency, copy: amounts)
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
