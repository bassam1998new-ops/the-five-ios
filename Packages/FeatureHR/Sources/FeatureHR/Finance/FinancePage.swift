import CoreContracts
import CoreNetwork
import DesignSystem
import Foundation
import Observation
import SwiftUI

/// The existing web Finance surface is paid payroll only. The strict-gated reports contract
/// supplies the current Cairo month and its history; never substitute the previous paid month.
struct PaidPayrollFinanceSnapshot: Sendable, Equatable {
    struct Row: Sendable, Equatable, Identifiable {
        let currency: String
        let payslips: Int
        let net: Decimal
        let employerCost: Decimal

        var id: String { currency }
    }

    let period: String
    let rows: [Row]

    init?(report: ReportCharts.Payroll, now: Date) {
        guard let zone = TimeZone(identifier: "Africa/Cairo") else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start else { return nil }
        let expected = (-11 ... 0).compactMap { offset -> String? in
            guard let date = calendar.date(byAdding: .month, value: offset, to: monthStart) else { return nil }
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard let year = parts.year, let month = parts.month else { return nil }
            return String(format: "%04d-%02d", year, month)
        }
        guard expected.count == 12, report.periods == expected, let current = expected.last,
              Set(report.series.map(\.currency)).count == report.series.count else { return nil }
        var currentRows: [Row] = []
        for currency in report.series {
            guard currency.currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil,
                  Set(currency.months.map(\.period)).count == currency.months.count,
                  currency.months.allSatisfy({ expected.contains($0.period) }) else { return nil }
            if let month = currency.months.first(where: { $0.period == current }) {
                guard month.payslips >= 0, month.net >= 0, month.employerCost >= 0 else { return nil }
                currentRows.append(Row(
                    currency: currency.currency, payslips: month.payslips, net: month.net,
                    employerCost: month.employerCost
                ))
            }
        }
        period = current
        rows = currentRows.sorted { $0.currency < $1.currency }
    }
}

@MainActor
@Observable
final class PaidPayrollFinanceModel {
    let context: HRFeatureContext
    let summary = LiveLoad<PaidPayrollFinanceSnapshot>()
    @ObservationIgnored private let access: BusinessPageAccess
    @ObservationIgnored private let now: () -> Date

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        access = context.api.businessPageAccess(context.scope) {
            context.has(.finance) && context.has(.reportCharts)
                && context.can(.management(.finance)) && context.canViewPaidPayrollReports
        }
        context.onRetirement { [weak self] in self?.summary.retire(APIProblem(.notAvailable)) }
    }

    /// The Finance catalogue must require both company-wide reaches. The server's reports
    /// payroll part additionally applies the salary-visibility preference and refuses missing access.
    var isOffered: Bool {
        context.has(.finance) && context.has(.reportCharts) && context.can(.management(.finance))
            && context.canViewPaidPayrollReports
    }

    func load() async {
        guard isOffered else { return }
        let result = await summary.load(fresh: true) { [access, now] in
            // Use the reports component that explicitly enforces salary visibility, not the older
            // financeSummary endpoint. Do not keep unrelated report parts or historical amounts.
            let response = await access.reportCharts(includePaidPayroll: true)
            return response.flatMap { charts in
                guard !charts.unavailable.contains(.paidPayroll), let payroll = charts.paidPayroll else {
                    return .failure(APIProblem(.notAvailable))
                }
                guard let current = PaidPayrollFinanceSnapshot(report: payroll, now: now()) else {
                    return .failure(APIProblem(.unreachable))
                }
                return .success(current)
            }
        }
        context.noteBusinessProblem(result)
    }
}

struct FinancePage: View {
    @State private var model: PaidPayrollFinanceModel
    @State private var privacy = AmountPrivacy.shared

    init(context: HRFeatureContext) {
        _model = State(initialValue: PaidPayrollFinanceModel(context: context))
    }

    private var language: FiveAppLanguage { model.context.language }
    private var amounts: PayslipsCopy { PayslipsCopy(language: language) }

    private func copy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Finance")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                if !model.isOffered || model.summary.problem?.kind == .notAvailable {
                    ContentUnavailableView {
                        Label(copy("paid.unavailable.title"), systemImage: "banknote")
                    } description: {
                        Text(copy("paid.unavailable.message"))
                    }
                    .accessibilityIdentifier("paid-payroll-unavailable")
                } else {
                    LiveStateView(
                        model.summary,
                        language: language,
                        retry: { await model.load() },
                        content: { current($0) }
                    )
                }
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .navigationTitle(copy("paid.title"))
        .toolbar {
            if model.isOffered {
                ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: amounts) }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .accessibilityIdentifier("finance-page")
    }

    @ViewBuilder
    private func current(_ summary: PaidPayrollFinanceSnapshot) -> some View {
        FiveSurface {
            FiveRecordRow(
                amounts.month(summary.period), subtitle: copy("paid.month"), detail: copy("paid.cairo"),
                leading: .symbol("calendar")
            )
        }
        if privacy.isHidden {
            FiveSurface {
                FiveEmptyRow(systemName: "eye.slash", text: copy("paid.hidden"))
            }
            .accessibilityIdentifier("finance-payroll-hidden")
        } else if summary.rows.isEmpty {
            FiveSurface {
                FiveEmptyRow(systemName: "banknote", text: copy("paid.empty"))
            }
            .accessibilityIdentifier("finance-payroll-empty")
        } else {
            ForEach(summary.rows) { row in
                FiveSurface {
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        FiveSectionHeading(row.currency)
                        EmployeeNote(text: copy("paid.net"))
                        AmountText(amount: row.net, currency: row.currency, copy: amounts, font: .five.largeTitle)
                        FinanceFact(
                            label: copy("paid.payslips"),
                            value: FiveLocale.formatInteger(row.payslips, locale: language.locale)
                        )
                        AmountRow(
                            label: copy("paid.employerCost"), amount: row.employerCost,
                            currency: row.currency, copy: amounts
                        )
                    }
                }
                .privacySensitive()
                .accessibilityIdentifier("finance-payroll-currency")
            }
        }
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
