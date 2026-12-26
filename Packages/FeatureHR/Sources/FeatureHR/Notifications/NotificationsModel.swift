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

    private var questionModels: [UUID: PayslipQuestionModel] = [:]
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
                questionModels.values.forEach { $0.retire() }
                questionModels = [:]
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
        _ item: NotificationItem, features: Set<HRServerFeature>, allowed: (HRSpaceDestination) -> Bool
    ) -> HRSpaceDestination? {
        let target = HRLinks.target(for: item.targetSection, features: features, allowed: allowed)
        setRefusal(target == .refused)
        if case let .page(destination) = target {
            return destination
        }
        return nil
    }

    /// Exact record destinations stay within the notification navigation stack. The recipient's
    /// current scope is checked again by the detail API, including after opening an older notice.
    func openQuestion(
        _ item: NotificationItem, features: Set<HRServerFeature>, allowed: (HRSpaceDestination) -> Bool
    ) -> NotificationQuestionLink? {
        switch NotificationQuestionLink.match(item.targetSection) {
        case .unrelated:
            return nil
        case .invalid:
            setRefusal(true)
            return nil
        case let .question(link):
            let permitted = link.isAllowed(features: features, allowed: allowed)
            setRefusal(!permitted)
            return permitted ? link : nil
        }
    }

    func payslipQuestionModel(_ id: UUID) -> PayslipQuestionModel {
        if let existing = questionModels[id] {
            return existing
        }
        let model = PayslipQuestionModel(id: id, api: api, scope: scope, report: report)
        questionModels[id] = model
        return model
    }

    private func setRefusal(_ refused: Bool) {
        isPageRefused = refused
        if refused {
            refusals += 1
        }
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
