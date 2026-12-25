import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

enum NotificationGroup: String, CaseIterable {
    case today
    case yesterday
    case earlier
}

struct NotificationSection: Equatable {
    let group: NotificationGroup
    let items: [NotificationItem]
}

@MainActor
@Observable
final class NotificationsModel {
    let list = LiveLoad<NotificationList>()
    private(set) var unreadCount = 0
    private(set) var filter = NotificationFilter.all
    /// The row whose "read" mark was not confirmed or was refused.
    private(set) var failedTarget: NotificationReadTarget?
    /// The last tapped row led to a page this person may not see.
    private(set) var isPageRefused = false
    /// Counts refused taps, so the message is brought back into view for each one.
    private(set) var refusals = 0

    private var writes: [NotificationReadTarget: SafeWrite<NotificationReadTarget, NotificationReadReceipt>] = [:]
    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void) {
        self.api = api
        self.scope = scope
        self.report = report
    }

    var failedWrite: SafeWrite<NotificationReadTarget, NotificationReadReceipt>? {
        failedTarget.flatMap { writes[$0] }
    }

    var isMarkingAll: Bool {
        writes[.all]?.isSending == true
    }

    func load(fresh: Bool = false) async {
        let asked = filter
        let problem = await list.load(fresh: fresh) { await api.notifications(scope, filter: asked) }
        if let problem {
            if problem.affectsAccount {
                report(problem)
            }
        } else if let value = list.value, !list.isLoading {
            unreadCount = value.unreadCount
        }
    }

    func choose(_ next: NotificationFilter) async {
        guard next != filter else { return }
        filter = next
        await load(fresh: true)
    }

    /// The page to open for a tapped row. A refusal is remembered, so the list can say so.
    func open(
        _ item: NotificationItem, features: Set<String>, allowed: (HRSpaceDestination) -> Bool
    ) -> HRSpaceDestination? {
        let target = NotificationRouting.target(for: item.targetSection, features: features, allowed: allowed)
        isPageRefused = target == .refused
        if isPageRefused {
            refusals += 1
        }
        if case let .page(destination) = target {
            return destination
        }
        return nil
    }

    func markRead(_ item: NotificationItem) async {
        guard item.isUnread else { return }
        await mark(.one(id: item.id))
    }

    func markAllRead() async {
        await mark(.all)
    }

    /// Also the end of a later check that came back confirmed.
    func confirmed(_ receipt: NotificationReadReceipt?) async {
        if let failedTarget {
            writes[failedTarget] = nil
        }
        failedTarget = nil
        // Without a receipt, the reload brings the count.
        unreadCount = receipt?.unreadCount ?? unreadCount
        await load()
    }

    private func mark(_ target: NotificationReadTarget) async {
        let write = writes[target] ?? makeWrite()
        writes[target] = write
        let receipt = await write.send(target)
        if write.isSaved {
            writes[target] = nil
            if failedTarget == target {
                failedTarget = nil
            }
            unreadCount = receipt?.unreadCount ?? unreadCount
            await load()
        } else if let problem = write.problem {
            failedTarget = target
            if problem.affectsAccount {
                report(problem)
            }
        }
    }

    private func makeWrite() -> SafeWrite<NotificationReadTarget, NotificationReadReceipt> {
        SafeWrite { [api, scope] target, key in
            await api.markNotificationsRead(scope, key: key, target: target)
        }
    }

    /// Calendar days in the company's time zone, newest first as the server sends them.
    static func sections(_ items: [NotificationItem], now: Date = Date()) -> [NotificationSection] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Africa/Cairo") ?? .gmt
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let grouped = Dictionary(grouping: items) { item -> NotificationGroup in
            if item.createdAt >= today {
                return .today
            }
            return item.createdAt >= yesterday ? .yesterday : .earlier
        }
        return NotificationGroup.allCases.compactMap { group in
            grouped[group].map { NotificationSection(group: group, items: $0) }
        }
    }
}

/// Where a tapped notification leads.
enum NotificationTarget: Equatable {
    case page(HRSpaceDestination)
    /// The app has the page, but this person may not see it.
    case refused
    /// The app has no page for this link, so the row is only marked read.
    case nothing
}

/// Website paths the app has a native page for.
enum NotificationRouting {
    private struct Route {
        let path: String
        let destinations: [HRSpaceDestination]
        /// A server feature the page needs beyond the destination itself.
        var feature: String?

        init(_ path: String, _ destinations: [HRSpaceDestination], feature: String? = nil) {
            self.path = path
            self.destinations = destinations
            self.feature = feature
        }
    }

    /// The first match wins, so a longer path comes before its parent.
    private static let routes: [Route] = [
        Route("/leave-mine", [.employee(.leave)]),
        Route("/leaves", [.management(.leaves)]),
        Route("/requests", [.management(.requests)]),
        Route("/payslips-mine", [.employee(.payslips)]),
        Route("/payroll/run", [.management(.payrollRuns), .management(.payrollOverview)]),
        Route("/payroll", [.management(.payrollOverview)]),
        Route("/pipeline", [.management(.hiringPipeline)]),
        Route("/candidates", [.management(.candidates)]),
        Route("/roles", [.management(.roles)]),
        Route("/hiring-links", [.management(.hiringLinks)]),
        Route("/calendar", [.management(.calendar)]),
        Route("/tasks", [.management(.tasks)]),
        // Without a management space, help lives on the account page.
        Route("/support", [.management(.support), .employee(.me)], feature: "support"),
        Route("/people", [.management(.people)]),
        Route("/attendance-mine", [.employee(.attendance)]),
        Route("/home/check-in", [.employee(.checkIn), .employee(.attendance)]),
        // A decision on an attendance correction links here.
        Route("/home", [.employee(.attendance), .employee(.home), .management(.home)]),
        Route("/documents-mine", [.employee(.documents)]),
        Route("/documents", [.management(.documents), .employee(.documents)]),
        Route("/me", [.employee(.me), .management(.profile)]),
    ]

    static func target(
        for section: String?, features: Set<String>, allowed: (HRSpaceDestination) -> Bool
    ) -> NotificationTarget {
        guard let path = section?.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init),
              let route = routes.first(where: { path == $0.path || path.hasPrefix($0.path + "/") })
        else { return .nothing }
        let isOn = route.feature.map(features.contains) ?? true
        guard isOn, let destination = route.destinations.first(where: allowed) else { return .refused }
        return .page(destination)
    }
}
