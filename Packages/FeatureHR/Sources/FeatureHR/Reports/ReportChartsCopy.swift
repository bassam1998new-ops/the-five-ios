import CoreNetwork
import DesignSystem
import Foundation

/// Turns the reports' numbers into bars and their words.
struct ReportChartsCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Reports")
    }

    private var amounts: PayslipsCopy {
        PayslipsCopy(language: language)
    }

    func attendance(_ days: [ReportCharts.Day]) -> FiveChartData {
        FiveChartData(
            layout: .columns,
            series: [
                .init(name: text("chart.present"), tone: .success),
                .init(name: text("chart.late"), tone: .warning),
                .init(name: text("chart.expected"), tone: .info),
            ],
            entries: days.map { day in
                FiveChartData.Entry(
                    id: day.date,
                    axis: date(day.date, "d"),
                    title: date(day.date, "EEE d MMMM"),
                    values: [
                        counted(day.present),
                        counted(day.late),
                        day.expected.map(counted) ?? .init(amount: nil, text: text("chart.unknown")),
                    ],
                    detail: "\(text("chart.missingCheckout")): \(day.missingCheckout) · "
                        + "\(text("chart.onLeave")): \(day.onLeave)"
                )
            }
        )
    }

    /// One currency over the months covered. A month with nothing paid has no bar.
    func payroll(_ series: ReportCharts.PaySeries, periods: [String]) -> FiveChartData {
        FiveChartData(
            layout: .columns,
            series: [
                .init(name: text("chart.net"), tone: .primary),
                .init(name: text("chart.employerCost"), tone: .info),
            ],
            entries: periods.map { period in
                let paid = series.months.first { $0.period == period }
                let nothing = FiveChartData.Value(amount: nil, text: text("chart.nothingPaid"))
                return FiveChartData.Entry(
                    id: period,
                    axis: date("\(period)-01", "MMM"),
                    title: amounts.month(period),
                    values: [
                        paid.map { money($0.net, series.currency) } ?? nothing,
                        paid.map { money($0.employerCost, series.currency) } ?? nothing,
                    ],
                    detail: paid.map { "\(text("chart.payslips")): \($0.payslips)" }
                )
            }
        )
    }

    func funnel(_ stages: [ReportCharts.Stage]) -> FiveChartData {
        FiveChartData(
            layout: .rows,
            series: [.init(name: text("chart.candidates"), tone: .primary)],
            entries: stages.map { stage in
                .init(id: stage.key, axis: stage.label, title: stage.label, values: [counted(stage.count)])
            }
        )
    }

    func recruiters(_ rows: [ReportCharts.Recruiter]) -> FiveChartData {
        FiveChartData(
            layout: .rows,
            series: [.init(name: text("chart.openRoles"), tone: .primary)],
            entries: rows.map { row in
                .init(id: row.id, axis: row.name, title: row.name, values: [counted(row.openRoles)])
            }
        )
    }

    private func counted(_ number: Int) -> FiveChartData.Value {
        .init(amount: Double(number), text: "\(number)")
    }

    private func money(_ amount: Decimal, _ currency: String) -> FiveChartData.Value {
        .init(amount: NSDecimalNumber(decimal: amount).doubleValue, text: amounts.money(amount, currency: currency))
    }

    private func date(_ day: String, _ template: String) -> String {
        guard let parsed = LeaveDay(day) else { return day }
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = LeaveDay.calendar
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: parsed.date)
    }
}
