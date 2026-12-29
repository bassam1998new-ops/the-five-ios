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
    private var failedTargets: [NotificationReadTarget] = []
    var failedTarget: NotificationReadTarget? {
        failedTargets.last
    }

    /// The last tapped row led to a page this person may not see.
    private(set) var isPageRefused = false
    /// Counts refused taps, so the message is brought back into view for each one.
    private(set) var refusals = 0

    private let questionStore: PayslipQuestionStore
    private var writes: [NotificationReadTarget: SafeWrite<NotificationReadTarget, NotificationReadReceipt>] = [:]
    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(
        api: LiveAPI, scope: SessionScope, questionStore: PayslipQuestionStore? = nil,
        report: @escaping @MainActor (APIProblem) -> Void
    ) {
        self.questionStore = questionStore ?? PayslipQuestionStore(scope: scope, authorityRevision: 0, space: .employee)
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
                questionStore.retire()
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
        questionStore.model(id: id, api: api, scope: scope, report: report)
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

    /// A notice callback belongs to the target/write captured when that notice was drawn.
    func confirmed(
        _ receipt: NotificationReadReceipt?, target: NotificationReadTarget,
        write: SafeWrite<NotificationReadTarget, NotificationReadReceipt>
    ) async {
        guard writes[target] === write, write.isSaved else { return }
        writes[target] = nil
        failedTargets.removeAll { $0 == target }
        // Only this original action is settled; a reload brings the authoritative current count.
        unreadCount = receipt?.unreadCount ?? unreadCount
        await load(fresh: true)
    }

    private func mark(_ target: NotificationReadTarget) async {
        let write = writes[target] ?? makeWrite()
        writes[target] = write
        let receipt = await write.send(target)
        guard writes[target] === write else { return }
        if write.isSaved {
            await confirmed(receipt, target: target, write: write)
        } else if let problem = write.problem {
            failedTargets.removeAll { $0 == target }
            failedTargets.append(target)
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
