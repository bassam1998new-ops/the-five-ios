import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// A page-local read. Keep no count after its route, feature, revision or Cairo day has retired.
@MainActor
@Observable
final class ManagementHomeOverviewModel {
    let context: HRFeatureContext
    let dashboard = LiveLoad<ManagementDashboard>()
    private(set) var evaluatedDay: String?
    private let now: () -> Date

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        context.onRetirement { [weak self] in self?.retire() }
    }

    var isAdmitted: Bool {
        context.space == .management && context.has(.home) && context.can(.management(.home))
    }

    private var today: String { WorkplaceTime.day(of: now()) }

    func current(on day: String) -> ManagementDashboard? {
        guard isAdmitted, day == today, evaluatedDay == day, dashboard.problem == nil
        else { return nil }
        return dashboard.value
    }

    func load() async {
        guard isAdmitted else { retire(); return }
        let day = today
        let revision = context.authorityRevision
        evaluatedDay = day
        let api = context.api.managementAdmitted { [weak self] in
            self?.isAdmitted == true && self?.today == day
        }
        let problem = await dashboard.load(fresh: true) {
            let response = await api.managementDashboard(
                context.scope, employeeID: context.employeeID, authorityRevision: revision, on: day
            )
            guard isAdmitted, today == day, !Task.isCancelled else {
                return .failure(APIProblem(.unreachable))
            }
            return response
        }
        guard isAdmitted, today == day, !Task.isCancelled else { return }
        context.reportManagementProblem(problem)
    }

    func retire() {
        evaluatedDay = nil
        dashboard.retire()
    }

    func visibleTiles(_ overview: ManagementHomeOverview) -> [ManagementHomeOverview.Tile] {
        guard current(on: today)?.overview == overview,
              overview.authorityRevision == context.authorityRevision, overview.evaluatedForCairoDate == today
        else { return [] }
        return overview.tiles.filter { tile in
            tile.reading.isAdmitted && context.can(subjectPage(tile.id))
        }
    }

    /// A destination is a shortcut only. A visible count does not confer a page grant.
    func destination(_ tile: ManagementHomeOverview.Tile) -> HRSpaceDestination? {
        guard let overview = current(on: today)?.overview, visibleTiles(overview).contains(tile)
        else { return nil }
        let page: HRSpaceDestination? = switch tile.destination {
        case .people: .management(.people)
        case .roles: .management(.roles)
        case .calendar: .management(.calendar)
        case nil: nil
        }
        return page.flatMap { context.can($0) ? $0 : nil }
    }

    func approvalReading(_ overview: ManagementHomeOverview, attendance: Bool) -> ManagementHomeReading? {
        let reading = attendance ? overview.attendanceCorrection : overview.leave
        guard current(on: today)?.overview == overview, reading.isAdmitted, context.can(.management(.requests)),
              context.can(attendance ? .management(.attendance) : .management(.leaves))
        else { return nil }
        return reading
    }

    private func subjectPage(_ id: ManagementHomeOverview.TileID) -> HRSpaceDestination {
        switch id {
        case .people: .management(.people)
        case .roles: .management(.roles)
        case .interviews: .management(.candidates)
        }
    }
}
