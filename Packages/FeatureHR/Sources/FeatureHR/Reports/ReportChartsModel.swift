import CoreContracts
import CoreNetwork
import DesignSystem
import Observation

/// The website's reports, for the pages that draw them.
@MainActor
@Observable
final class ReportChartsModel {
    let context: HRFeatureContext
    let charts = LiveLoad<ReportCharts>()

    init(context: HRFeatureContext) {
        self.context = context
    }

    var isOffered: Bool {
        context.has(.reportCharts)
    }

    /// A reports grant alone does not authorize payroll amounts.
    var isPaidPayrollOffered: Bool {
        isOffered && context.canViewPaidPayrollReports
    }

    func load() async {
        guard isOffered else { return }
        let includePaidPayroll = isPaidPayrollOffered
        await context.noteEmployeeProblem(charts.load { [context] in
            await context.api.reportCharts(context.scope, includePaidPayroll: includePaidPayroll)
        })
    }
}

/// A company reports grant must never stand in for a Payroll grant.
extension HRFeatureContext {
    var canViewPaidPayrollReports: Bool {
        has(.payroll) && can(.management(.payrollOverview))
    }
}
