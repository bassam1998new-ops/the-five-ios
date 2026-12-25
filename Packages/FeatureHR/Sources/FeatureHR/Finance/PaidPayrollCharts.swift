import CoreNetwork
import DesignSystem
import SwiftUI

/// Paid payroll month by month, a chart for each currency.
struct PaidPayrollCharts: View {
    let model: ReportChartsModel
    @State private var privacy = AmountPrivacy.shared

    private var copy: ReportChartsCopy {
        ReportChartsCopy(language: model.context.language)
    }

    var body: some View {
        LiveStateView(model.charts, language: model.context.language, retry: { await model.load() }, content: {
            cards($0)
        })
    }

    @ViewBuilder
    private func cards(_ charts: ReportCharts) -> some View {
        if let payroll = charts.paidPayroll {
            if payroll.series.isEmpty {
                EmployeeCard(title: copy.text("chart.paidPayroll")) {
                    EmployeeNote(text: copy.text("chart.noPay"))
                }
            }
            ForEach(payroll.series) { series in
                ReportChartCard(
                    title: "\(copy.text("chart.paidPayroll")) (\(series.currency))",
                    data: copy.payroll(series, periods: payroll.periods),
                    copy: copy,
                    empty: privacy.isHidden ? copy.text("chart.amountsHidden") : nil
                )
                .accessibilityIdentifier("report-payroll-\(series.currency)")
            }
        }
        if charts.unavailable.contains(.paidPayroll) {
            EmployeeCard(title: copy.text("chart.paidPayroll")) {
                EmployeeNote(text: copy.text("chart.unavailable"))
            }
        }
    }
}
