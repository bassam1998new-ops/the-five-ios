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
        // Pay visibility can change independently of the workspace grant; never keep old payroll amounts
        // while a new server read cannot verify that the salary setting still allows them.
        await context.noteEmployeeProblem(charts.load(fresh: includePaidPayroll) { [context] in
            await context.api.reportCharts(context.scope, includePaidPayroll: includePaidPayroll)
        })
    }
}

/// An admitted Finance destination proves both company-wide reaches through the catalogue.
/// A team payroll destination or a general reports grant alone cannot admit paid amounts or counts.
extension HRFeatureContext {
    var canViewPaidPayrollReports: Bool {
        has(.finance) && has(.payroll) && has(.reportCharts)
            && can(.management(.finance)) && can(.management(.payrollOverview))
    }
}
