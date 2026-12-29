import CoreContracts
@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private actor WorkRecordFixtureWire: ClientTransport {
    enum Mode: Sendable, Equatable { case recorded, shortPages, duplicate }
    let server: PreviewServer
    let mode: Mode
    private var armedOperation: String?
    private var waiting: CheckedContinuation<Void, Never>?
    private(set) var offsets: [Int] = []

    init(_ server: PreviewServer, mode: Mode = .recorded) {
        self.server = server
        self.mode = mode
    }

    func arm(_ operation: String) { armedOperation = operation }

    func waitForArrival() async -> Bool {
        for _ in 0 ..< 400 {
            if waiting != nil { return true }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return false }
        }
        return false
    }

    func release() {
        armedOperation = nil
        waiting?.resume()
        waiting = nil
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        if armedOperation == operationID {
            armedOperation = nil
            await withCheckedContinuation { waiting = $0 }
        }
        guard operationID == "getAssetsIdEvents", let content, response.status.code == 200, mode != .recorded
        else { return (response, content) }
        let parts = try #require(URLComponents(string: request.path ?? ""))
        let rawOffset = try #require(parts.queryItems?.first(where: { $0.name == "offset" })?.value)
        let offset = try #require(Int(rawOffset))
        offsets.append(offset)
        let bytes = try await Data(collecting: content, upTo: 1024 * 1024)
        var envelope = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        var page = try #require(data["page"] as? [String: Any])
        let number = mode == .duplicate ? 0 : offset
        let event: [String: Any] = [
            "id": String(format: "00000000-0000-4000-8000-%012d", 7800 + number), "kind": "note",
            "employeeId": NSNull(), "employeeName": NSNull(), "note": "Synthetic recorded page",
            "at": "2030-01-01T00:00:00Z",
        ]
        data["events"] = [event]
        // Exact raw consumed offset, even when the response has fewer than the requested 100 rows.
        page["nextOffset"] = offset + 1
        data["page"] = page
        envelope["data"] = data
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

@MainActor
@Suite("Selected Work Tools read lifetime")
struct WorkRecordLifetimeTests {
    private struct Fixture {
        let signed: SignedIn
        let wire: WorkRecordFixtureWire
        let context: HRFeatureContext
        let lease: HRFeatureRetirement
    }

    private func fixture(mode: WorkRecordFixtureWire.Mode = .recorded) async throws -> Fixture {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["tasks", "assets"]))
        let base = try await signed.context(features: [.tasks, .assets], space: .management)
        let wire = WorkRecordFixtureWire(signed.server, mode: mode)
        let api = LiveAPI(
            serverURL: signed.api.serverURL,
            network: signed.api.network,
            authorization: signed.api.authorization,
            transport: wire
        )
        let lease = HRFeatureRetirement()
        let context = HRFeatureContext(
            scope: base.scope,
            api: api,
            space: base.space,
            organizationName: base.organizationName,
            employeeID: base.employeeID,
            destinations: base.destinations,
            features: base.features,
            language: base.language,
            open: base.open,
            report: base.report,
            account: base.account,
            retirement: lease
        )
        return Fixture(signed: signed, wire: wire, context: context, lease: lease)
    }

    private func asset(_ setup: Fixture) async throws -> Asset {
        let list = try await setup.signed.api.assets(setup.context.scope, status: nil).get()
        return try #require(list.assets.first { $0.code == "PH-001" })
    }

    @Test func taskReloadRetiresTheExactOpenedRecordAndALateLinkReplyCannotReturn() async throws {
        let setup = try await fixture()
        let list = TasksModel(context: setup.context)
        await list.load()
        let task = try #require(list.list.value?.first { $0.title == "Send the sample report" })
        let form = try #require(list.form(for: task))
        let links = try #require(form.links)
        await links.reload()
        #expect(links.value?.taskID == task.id && links.value?.people.count == 1)
        await setup.wire.arm("getTasksIdLinks")
        let pending = Task { await links.reload() }
        defer { pending.cancel(); Task { await setup.wire.release() } }
        try #require(await setup.wire.waitForArrival())
        await list.load()
        #expect(links.isRetired && links.value == nil && !links.reading.isLoading)
        await setup.wire.release()
        await pending.value
        let requests = await setup.signed.server.requests
        await links.reload()
        #expect(links.value == nil)
        #expect(await setup.signed.server.requests == requests)
    }

    @Test func selectedTaskVersionChangesAndRetiredRouteCannotReopenItsLinks() async throws {
        let setup = try await fixture()
        let list = TasksModel(context: setup.context)
        await list.load()
        let selected = try #require(list.list.value?.first)
        let links = try #require(list.form(for: selected)?.links)
        let fields = TaskFields(
            title: "Synthetic new task version",
            notes: "",
            priority: .normal,
            dueDay: nil,
            dueTime: nil
        )
        _ = try await setup.signed.api.updateTask(
            setup.context.scope,
            id: selected.id,
            version: selected.version,
            fields
        ).get()
        await links.reload()
        #expect(links.isRetired && links.value == nil)
        list.view = .open
        await list.load()
        let fresh = try #require(list.list.value?.first { $0.id == selected.id })
        #expect(fresh.version != selected.version && list.form(for: selected) == nil)
        let current = try #require(list.form(for: fresh)?.links)
        await current.reload()
        #expect(current.value?.version == fresh.version)
        setup.lease.retire()
        #expect(current.value == nil && current.isRetired)
        let before = await setup.signed.server.requests
        await current.reload()
        #expect(await setup.signed.server.requests == before)
    }

    @Test func historyConsumesShortPagesAndStopsAtExplicitBoundRatherThanPretendingDone() async throws {
        let setup = try await fixture(mode: .shortPages)
        let history = AssetCustodyHistoryModel(context: setup.context)
        let selected = try await asset(setup)
        history.select(selected) { true }
        await history.reload()
        for _ in 0 ..< 4 { await history.more() }
        #expect(history.events?.count == 5 && history.isBounded && !history.hasMore)
        #expect(await setup.wire.offsets == [0, 1, 2, 3, 4])
        await history.more()
        #expect(await setup.wire.offsets == [0, 1, 2, 3, 4])
        setup.lease.retire()
        #expect(history.events == nil && history.nextOffset == nil && !history.isLoading)
        #expect(await setup.signed.server.writeKeys.isEmpty)
    }

    @Test func duplicateOrChangedParentPageDiscardsMixedCustodyHistory() async throws {
        let duplicate = try await fixture(mode: .duplicate)
        let first = AssetCustodyHistoryModel(context: duplicate.context)
        let original = try await asset(duplicate)
        first.select(original) { true }
        await first.reload()
        #expect(first.events?.count == 1)
        await first.more()
        #expect(first.events == nil && first.requiresParentRefresh && first.problem?.kind == .unreachable)
        let changed = try await fixture(mode: .shortPages)
        let second = AssetCustodyHistoryModel(context: changed.context)
        let selected = try await asset(changed)
        second.select(selected) { true }
        await second.reload()
        let fields = AssetFields(name: selected.name, code: selected.code ?? "", category: selected.category ?? "",
                                 location: selected.location ?? "", notes: "Synthetic changed version")
        _ = try await changed.signed.api.updateAsset(
            changed.context.scope,
            id: selected.id,
            stamp: selected.stamp,
            fields
        ).get()
        await second.more()
        #expect(second.events == nil && second.requiresParentRefresh && second.problem?.kind == .conflict)
    }

    @Test func departingAssetDetailClearsHistoryAndItsLateAnswerCannotEraseAReopenedDetail() async throws {
        let setup = try await fixture()
        let selected = try await asset(setup)
        let detail = AssetDetailModel(
            context: setup.context,
            asset: selected,
            names: [:],
            canManage: true,
            listChanged: {}
        )
        detail.openHistory()
        await detail.reload()
        await detail.history.reload()
        #expect(detail.history.events?.map(\.kind) == [.note, .issued])
        await setup.wire.arm("getAssetsIdEvents")
        let pending = Task { await detail.history.reload() }
        defer { pending.cancel(); Task { await setup.wire.release() } }
        try #require(await setup.wire.waitForArrival())
        detail.closeHistory()
        #expect(detail.history.events == nil)
        detail.openHistory()
        await detail.reload()
        await detail.history.reload()
        let fresh = try #require(detail.history.events)
        await setup.wire.release()
        await pending.value
        #expect(detail.history.events == fresh)
        setup.lease.retire()
        let before = await setup.signed.server.requests
        await detail.reload()
        #expect(detail.history.events == nil)
        #expect(await setup.signed.server.requests == before)
    }
}
