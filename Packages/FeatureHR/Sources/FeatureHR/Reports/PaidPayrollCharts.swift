import CoreNetwork
import DesignSystem
import SwiftUI

/// Paid payroll month by month, for an independently authorized payroll viewer.
struct PaidPayrollCharts: View {
    let charts: ReportCharts
    let language: FiveAppLanguage
    @State private var privacy = AmountPrivacy.shared

    private var copy: ReportChartsCopy {
        ReportChartsCopy(language: language)
    }

    var body: some View {
        if let payroll = charts.paidPayroll {
            if privacy.isHidden {
                FiveSurface {
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        FiveSectionHeading(copy.text("chart.paidPayroll"))
                        EmployeeNote(text: copy.text("chart.amountsHidden"))
                    }
                }
                .accessibilityIdentifier("report-payroll-hidden")
            } else if payroll.series.isEmpty {
                FiveSurface {
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        FiveSectionHeading(copy.text("chart.paidPayroll"))
                        EmployeeNote(text: copy.text("chart.noPay"))
                    }
                }
            } else {
                ForEach(payroll.series) { series in
                    ReportChartCard(
                        title: "\(copy.text("chart.paidPayroll")) (\(series.currency))",
                        data: copy.payroll(series, periods: payroll.periods),
                        copy: copy
                    )
                    .privacySensitive()
                    .accessibilityIdentifier("report-payroll-\(series.currency)")
                }
            }
        } else if charts.unavailable.contains(.paidPayroll) {
            FiveSurface {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    FiveSectionHeading(copy.text("chart.paidPayroll"))
                    EmployeeNote(text: copy.text("chart.unavailable"))
                }
            }
        }
    }
}
