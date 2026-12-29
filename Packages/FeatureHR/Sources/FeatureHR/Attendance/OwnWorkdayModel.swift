import CoreNetwork
import Foundation
import Observation

/// A page-local schedule read. It never admits a location, camera, timer or attendance write.
@MainActor
@Observable
final class OwnWorkdayModel {
    let context: HRFeatureContext
    let schedule = LiveLoad<OwnWorkday>()
    @ObservationIgnored private let now: () -> Date

    init(context: HRFeatureContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
        _ = context.onRetirement { [weak self] in self?.schedule.retire() }
    }

    var isAdmitted: Bool {
        context.admitsOwn(.checkIn, requiring: [.checkin])
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    /// A minute observation is for presentation only; never polled from the server.
    func currentWorkday(on evaluatedDay: String) -> OwnWorkday? {
        guard isAdmitted, today == evaluatedDay,
              let workday = schedule.value, workday.day == evaluatedDay else { return nil }
        return workday
    }

    func load() async {
        guard isAdmitted else { return }
        let expected = today
        let api = context.ownAPI(.checkIn, requiring: [.checkin]) { [weak self] in self?.today == expected }
        let problem = await schedule.load(fresh: true) {
            let result = await api.ownWorkday(context.scope, expectedDay: expected)
            guard isAdmitted, today == expected, !Task.isCancelled else {
                return .failure(APIProblem(.unreachable))
            }
            return result
        }
        guard isAdmitted, today == expected, !Task.isCancelled, let problem else { return }
        // This optional route can deny a disabled Check-in stage. Refusing this schedule alone
        // is not proof of an account-wide revocation or a request to reopen the same route.
        if [.signedOut, .updateRequired].contains(problem.kind) { context.report(problem) }
    }
}
