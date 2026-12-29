import CoreContracts
import CoreNetwork
@testable import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Notifications")
struct NotificationsModelTests {
    private func target(
        _ section: String?, features: Set<HRServerFeature> = [], _ allowed: Set<HRSpaceDestination>
    ) -> HRLinkTarget {
        HRLinks.target(for: section, features: features, allowed: allowed.contains)
    }

    @Test func aPageOpensOnlyWhenThePersonMayOpenIt() {
        let mine: Set<HRSpaceDestination> = [.employee(.leave), .employee(.me)]
        #expect(target("/leave-mine?request=1", mine) == .page(.employee(.leave)))
        #expect(target("/me", mine) == .page(.employee(.me)))
        #expect(target("/home", [.employee(.home)]) == .page(.employee(.home)))
        #expect(target("/payslips-mine", mine) == .refused)
        #expect(target("/meetings", mine) == .nothing)
        #expect(target(nil, mine) == .nothing)
    }

    @Test(arguments: [
        ("/requests?request=1", ManagementSpaceDestination.requests),
        ("/leaves?request=1", .leaves),
        ("/payroll", .payrollOverview),
        ("/payroll/run/1", .payrollRuns),
        ("/pipeline?role=1&candidate=2", .hiringPipeline),
        ("/candidates?candidate=1", .candidates),
        ("/roles?role=1", .roles),
        ("/hiring-links", .hiringLinks),
        ("/calendar", .calendar),
        ("/tasks", .tasks),
        ("/support", .support),
        ("/documents", .documents),
        ("/people/1", .people),
        ("/people?tab=requests", .people),
    ])
    func officeLinksOpenTheirPageOrAreRefused(link: String, page: ManagementSpaceDestination) {
        #expect(target(link, features: [.support], [.management(page)]) == .page(.management(page)))
        #expect(target(link, features: [.support], [.employee(.home)]) == .refused)
    }

    @Test func supportWithoutAManagementSpaceIsOnTheAccountPageWhileItIsOn() {
        let mine: Set<HRSpaceDestination> = [.employee(.me)]
        #expect(target("/support", features: [.support], mine) == .page(.employee(.me)))
        #expect(target("/support", mine) == .refused, "the account page shows no help when support is off")
    }

    @Test func aRefusedTapIsSaidOnTheListUntilAPageOpens() async throws {
        let me = try await SignedIn(.employee)
        let model = NotificationsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        let item = try #require(model.list.value?.items.first { $0.targetSection != nil })
        #expect(model.open(item, features: [], allowed: { _ in false }) == nil)
        #expect(model.isPageRefused)
        #expect(model.refusals == 1)
        #expect(model.open(item, features: [], allowed: { _ in false }) == nil)
        #expect(model.refusals == 2, "a second refused tap scrolls to the message again")
        #expect(model.open(item, features: [.support], allowed: { _ in true }) != nil)
        #expect(!model.isPageRefused)
        #expect(model.refusals == 2)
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
        await model.confirmed(nil, target: .one(id: items[0].id), write: write)
        #expect(model.failedWrite == nil)
        #expect(model.unreadCount == 2)
        let keys = await me.server.writeKeys
        #expect(keys.first == keys.last && keys.count == 3)

        await model.markAllRead()
        #expect(model.unreadCount == 0)
        await model.choose(.unread)
        #expect(model.list.value?.items.isEmpty == true)
    }

    @Test func anotherFailedRowSurvivesAnOlderConfirmation() async throws {
        let me = try await SignedIn(.employee)
        let model = NotificationsModel(api: me.api, scope: me.scope) { _ in }
        await model.load()
        let items = try #require(model.list.value?.items)
        let first = NotificationReadTarget.one(id: items[0].id)
        let second = NotificationReadTarget.one(id: items[1].id)
        await me.server.failNext("/v1/notifications/read", .answerLost)
        await model.markRead(items[0])
        let original = try #require(model.failedWrite)
        #expect(model.failedTarget == first)
        let hold = PreviewResponseHold()
        await me.server.failNext("/v1/notifications/read", .held(hold))
        let checking = Task { await original.retry() }
        defer {
            checking.cancel()
            Task { await hold.release() }
        }
        #expect(await hold.waitForArrival())
        await me.server.failNext("/v1/notifications/read", .answerLost)
        await model.markRead(items[1])
        let other = try #require(model.failedWrite)
        #expect(model.failedTarget == second && original !== other)

        // The callback for the held older notice arrives after the later failed mark.
        await hold.release()
        let receipt = await checking.value
        #expect(original.isSaved)
        await model.confirmed(receipt, target: first, write: original)
        #expect(model.failedTarget == second && model.failedWrite === other)
        #expect(other.unconfirmedDraft == second)
        let otherReceipt = await other.retry()
        await model.confirmed(otherReceipt, target: second, write: other)
        #expect(model.failedWrite == nil && model.failedTarget == nil)
        let keys = await me.server.writeKeys
        #expect(keys.count == 4 && keys[0] == keys[1] && keys[2] == keys[3] && keys[0] != keys[2])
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
