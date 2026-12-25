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

    func load() async {
        guard isOffered else { return }
        await context.noteEmployeeProblem(charts.load { [context] in await context.api.reportCharts(context.scope) })
    }
}
