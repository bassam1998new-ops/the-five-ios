import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Notifications")
struct NotificationsModelTests {
    @Test func aPageOpensOnlyWhenThePersonMayOpenIt() {
        let mine: Set<HRSpaceDestination> = [.employee(.leave), .employee(.me)]
        func route(_ section: String?) -> HRSpaceDestination? {
            NotificationRouting.destination(for: section, allowed: mine.contains)
        }
        #expect(route("/leave-mine?request=1") == .employee(.leave))
        #expect(route("/me") == .employee(.me))
        #expect(route("/meetings") == nil)
        #expect(NotificationRouting.destination(for: "/home", allowed: { $0 == .employee(.home) }) == .employee(.home))
        #expect(route("/payslips-mine") == nil)
        #expect(route(nil) == nil)
    }

    @Test func rowsAreGroupedByDayAndMarkedReadOnceEach() async throws {
        let me = try await SignedIn(.employee)
        let model = NotificationsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        let items = try #require(model.list.value?.items)
        #expect(model.unreadCount == 4)
        #expect(NotificationsModel.sections(items).map(\.group) == [.today, .yesterday, .earlier])

        await me.server.failNext("/v1/notifications/read", .answerLost)
        await model.markRead(items[0])
        #expect(model.failedWrite?.unconfirmedDraft == .one(id: items[0].id))
        await model.markRead(items[1])
        #expect(model.unreadCount == 2, "one unconfirmed row does not lock the others")
        let write = try #require(model.failedWrite)
        await write.retry()
        #expect(write.isSaved)
        await model.confirmed(nil)
        #expect(model.failedWrite == nil)
        #expect(model.unreadCount == 2)
        let keys = await me.server.writeKeys
        #expect(keys.first == keys.last && keys.count == 3)

        await model.markAllRead()
        #expect(model.unreadCount == 0)
        await model.choose(.unread)
        #expect(model.list.value?.items.isEmpty == true)
    }

    @Test(arguments: ["Account", "Notifications"])
    func everyWordExistsInBothLanguages(table: String) {
        let english = FiveFeatureLocalization.keys(language: .english, table: table)
        #expect(!english.isEmpty)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: table))
    }

    @Test func unreadCountsUseArabicPluralForms() {
        #expect(NotificationsCopy.unread(2, .arabic) == "تحديثان جديدان")
        #expect(NotificationsCopy.unread(5, .arabic) == "5 تحديثات جديدة")
        #expect(NotificationsCopy.unread(1, .english) == "1 new")
        #expect(NotificationsCopy.badge(140) == "99+")
    }
}
