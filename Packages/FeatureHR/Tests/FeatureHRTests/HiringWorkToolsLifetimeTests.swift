import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Hiring and Work Tools current scoped reads and reviewed intents")
struct HiringWorkToolsLifetimeTests {
    private struct Row: Equatable, Sendable, Identifiable {
        let id = UUID()
    }

    private struct Page: HiringList {
        let rows: [Row]
        let total: Int
    }

    private func context(_ signed: SignedIn, retirement: HRFeatureRetirement) async throws -> HRFeatureContext {
        let base = try await signed.context(features: [.tasks], space: .management)
        return HRFeatureContext(
            scope: base.scope, api: base.api, space: base.space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations, features: base.features,
            language: base.language, open: base.open, report: base.report, account: base.account,
            retirement: retirement
        )
    }

    @Test func shortAndDuplicateOnlyHiringPagesConsumeRawOffsetsWithoutClaimingAllRows() async throws {
        let one = Row(), two = Row(), three = Row()
        let pages = HiringPages<HiringNoQuestion, Page>(pageSize: 2)
        var offsets: [Int] = []
        let read: HiringPages<HiringNoQuestion, Page>.Read = { _, _, offset in
            offsets.append(offset)
            return .success(Page(rows: offset == 0 ? [one, two] : (offset == 2 ? [two] : [three]), total: 6))
        }
        #expect(await pages.reload(HiringNoQuestion(), read: read) == nil)
        #expect(pages.consumedOffset == 2 && pages.hasMore)
        #expect(await pages.loadMore(read: read) == nil)
        #expect(pages.consumedOffset == 4 && pages.hasMore && pages.load.value?.rows == [one, two])
        #expect(await pages.loadMore(read: read) == nil)
        #expect(offsets == [0, 2, 4] && !pages.hasMore && pages.isPartial)
        #expect(pages.load.value?.rows == [one, two, three] && pages.load.value?.total == 6)
    }

    @Test func anUnansweredTaskCreateRetainsOneExactKeyAndRejectsANewFormSend() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["tasks"]))
        let lease = HRFeatureRetirement()
        let current = try await context(signed, retirement: lease)
        let model = TasksModel(context: current)
        model.view = .open
        await model.load()
        let form = TaskFormModel(context: current, task: nil, write: model.write, reload: model.load)
        form.title = "Sample reviewed task"
        await signed.server.failNext("/v1/tasks", .answerLost)
        #expect(await !form.save())
        #expect(model.write.canRetryReviewed)
        let keys = await signed.server.writeKeys
        let conflicting = TaskFormModel(context: current, task: nil, write: model.write, reload: model.load)
        conflicting.title = "Different sample task"
        #expect(await !conflicting.save())
        #expect(await signed.server.writeKeys == keys)

        await model.write.retryReviewed()
        #expect(model.write.savedEarlier && !model.write.canRetryReviewed)
        #expect(await signed.server.writeKeys.count == keys.count + 1)
        #expect(await signed.server.writeKeys.last == keys.last)
        #expect(model.list.value?.filter { $0.title == form.title }.count == 1)
        #expect(model.list.value?.contains { $0.title == conflicting.title } == false)
        #expect(await !form.save())
    }

    @Test func retiredFeatureClearsTasksAndBlocksOldTypedReadAndWriteAtTheWire() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["tasks"]))
        let lease = HRFeatureRetirement()
        let current = try await context(signed, retirement: lease)
        let model = TasksModel(context: current)
        model.view = .open
        await model.load()
        #expect(model.list.value?.isEmpty == false)
        let guarded = current.currentWorkAPI
        let requests = await signed.server.requests
        lease.retire()
        #expect(model.list.value == nil && !current.isCurrent())
        let fields = TaskFields(title: "Unsent", notes: "", priority: .normal, dueDay: nil, dueTime: nil)
        let read = await guarded.taskPage(current.scope, .open)
        let write = await guarded.createTask(current.scope, key: UUID(), fields)
        guard case let .failure(readProblem) = read, case let .failure(writeProblem) = write else {
            Issue.record("A retired route must not have a current typed response")
            return
        }
        #expect(readProblem.kind == .signedOut && writeProblem.kind == .signedOut)
        #expect(await signed.server.requests == requests)
    }

    @Test func assetAndHiringLinkFiltersKeepOnlyTheServerSelectedRecords() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["assets", "hiring"]))
        let unfiltered = try await signed.api.assets(signed.scope, status: nil).get()
        let assigned = try #require(unfiltered.assets.first { $0.holderID != nil })
        let filtered = try await signed.api.assets(
            signed.scope, status: assigned.status, category: assigned.category, assignedEmployeeID: assigned.holderID
        ).get()
        #expect(filtered.assets.map(\.id) == [assigned.id])
        let links = try await signed.api.hiringLinks(signed.scope).get()
        let selected = try #require(links.links.first)
        let roleLinks = try await signed.api.hiringLinks(
            signed.scope, roleID: selected.roleID, status: selected.status
        ).get()
        #expect(roleLinks.links.contains(selected))
        #expect(roleLinks.links.allSatisfy { $0.roleID == selected.roleID && $0.status == selected.status })
    }
}
