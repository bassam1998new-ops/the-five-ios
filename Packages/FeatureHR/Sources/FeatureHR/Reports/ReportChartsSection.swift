import CoreNetwork
import DesignSystem
import SwiftUI

/// The Reports page's charts, including paid payroll only with separate payroll access.
struct ReportChartsSection: View {
    let model: ReportChartsModel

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
        if let days = charts.attendance {
            ReportChartCard(
                title: copy.text("chart.attendance"), data: copy.attendance(days), copy: copy,
                empty: days.isEmpty ? copy.text("chart.noDays") : nil
            )
            .accessibilityIdentifier("report-attendance")
        }
        if let stages = charts.hiringFunnel {
            ReportChartCard(
                title: copy.text("chart.hiringFunnel"), data: copy.funnel(stages), copy: copy,
                empty: stages.allSatisfy { $0.count == 0 } ? copy.text("chart.noCandidates") : nil
            )
            .accessibilityIdentifier("report-funnel")
        }
        if let openRoles = charts.openRoles {
            EmployeeCard(title: copy.text("chart.openRoles")) {
                FinanceFact(label: copy.text("chart.openRoles.total"), value: "\(openRoles.total)")
                if let recruiters = openRoles.recruiters, !recruiters.isEmpty {
                    FiveBarChart(copy.recruiters(recruiters), numbersTitle: copy.text("chart.numbers"))
                }
            }
            .accessibilityIdentifier("report-open-roles")
        }
        if model.isPaidPayrollOffered {
            PaidPayrollCharts(charts: charts, language: model.context.language)
        }
        ForEach([ReportCharts.Kind.attendance, .hiringFunnel, .openRoles], id: \.self) { kind in
            if charts.unavailable.contains(kind) {
                EmployeeCard(title: copy.text("chart.\(kind.rawValue)")) {
                    EmployeeNote(text: copy.text("chart.unavailable"))
                }
            }
        }
    }
}
