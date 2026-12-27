import CoreContracts
import CoreNetwork
import DesignSystem
import Foundation
import Observation

/// The website's reports, for the pages that draw them.
@MainActor
@Observable
final class ReportChartsModel {
    let context: HRFeatureContext
    let charts = LiveLoad<ReportCharts>()
    @ObservationIgnored private let access: BusinessPageAccess
    @ObservationIgnored private var generation = UUID()

    init(context: HRFeatureContext) {
        self.context = context
        access = context.businessAccess(.reportCharts)
        context.onRetirement { [weak self] in
            self?.generation = UUID()
            self?.charts.retire(APIProblem(.notAvailable))
        }
    }

    var isOffered: Bool {
        context.has(.reportCharts)
    }

    /// A reports grant alone does not authorize payroll amounts.
    var isPaidPayrollOffered: Bool {
        isOffered && context.canViewPaidPayrollReports
    }

    /// Only the actual admitted Management reports destination may keep the hiring advisory.
    /// Finance, employee space, unknown features and absent admission do not receive it.
    private var isHiringExportPolicyOffered: Bool {
        isOffered && context.has(.reports) && context.space == .management
            && context.can(.management(.reports))
    }

    func load() async {
        generation = UUID()
        guard isOffered else { return }
        let includePaidPayroll = isPaidPayrollOffered
        let includeHiringExportPolicy = isHiringExportPolicyOffered
        // Salary visibility and advisory export policy can change independently of navigation.
        // Never retain either previous answer during a fresh read that has not yet verified it.
        let problem = await charts.load(fresh: true) {
            await access.reportCharts(
                includePaidPayroll: includePaidPayroll, includeHiringExportPolicy: includeHiringExportPolicy
            )
        }
        context.noteBusinessProblem(problem)
    }

    /// The advisory status of the latest verified read, not permission to create or export anything.
    /// A future export action would need its own server authorization; no such action exists here.
    func hiringExportStatus(
        for target: ReportCharts.HiringExportTarget
    ) async -> ReportCharts.HiringExportStatus {
        guard isHiringExportPolicyOffered, !charts.isLoading, charts.problem == nil,
              let snapshot = charts.value, let policy = snapshot.hiringExportPolicy else { return .unavailable }
        let visible = switch target {
        case .funnel: snapshot.hiringFunnel != nil && !snapshot.unavailable.contains(.hiringFunnel)
        case .recruiterLeaderboard: snapshot.openRoles?.recruiters != nil && !snapshot.unavailable.contains(.openRoles)
        }
        guard visible else { return .unavailable }
        let asked = generation
        guard await access.scopeIsCurrent(),
              asked == generation, !Task.isCancelled, isHiringExportPolicyOffered,
              !charts.isLoading, charts.problem == nil,
              charts.value == snapshot else { return .unavailable }
        return policy.status(for: target)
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
