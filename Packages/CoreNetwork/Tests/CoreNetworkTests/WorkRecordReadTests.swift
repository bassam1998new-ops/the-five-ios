import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct RecordReplyWire: ClientTransport {
    enum Change: Sendable, Equatable {
        case wrongTask, changedTask, duplicatePeople, hiddenExtraID, falseTask
        case wrongAsset, changedStamp, wrongOffset, wrongLimit, wrongNext, duplicateEvents, malformedEvent,
             fractionalEvent
        case missingNext, missingEmployeeID, missingEmployeeName, missingNote
        var operation: String {
            switch self {
            case .wrongTask, .changedTask, .duplicatePeople, .hiddenExtraID, .falseTask: "getTasksIdLinks"
            default: "getAssetsIdEvents"
            }
        }
    }

    let server: PreviewServer
    let change: Change

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard operationID == change.operation, let content,
              response.status.code == 200 else { return (response, content) }
        let bytes = try await Data(collecting: content, upTo: 1024 * 1024)
        var envelope = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        switch change {
        case .wrongTask: data["taskId"] = UUID().uuidString
        case .changedTask: data["taskVersion"] = 99
        case .duplicatePeople:
            let people = try #require(data["people"] as? [[String: Any]])
            data["people"] = people + people
        case .hiddenExtraID:
            data["entity"] = ["state": "unavailable", "id": UUID().uuidString, "kind": "employee"]
        case .falseTask: envelope["ok"] = false
        case .wrongAsset: data["assetId"] = UUID().uuidString
        case .changedStamp: data["assetUpdatedAt"] = "2030-01-01T00:00:00.123457Z"
        case .wrongOffset, .wrongLimit, .wrongNext, .missingNext:
            var page = try #require(data["page"] as? [String: Any])
            switch change {
            case .wrongOffset: page["offset"] = 3
            case .wrongLimit: page["limit"] = 5
            case .missingNext: page.removeValue(forKey: "nextOffset")
            default: page["nextOffset"] = 99
            }
            data["page"] = page
        case .duplicateEvents, .malformedEvent, .fractionalEvent, .missingEmployeeID, .missingEmployeeName,
             .missingNote:
            var events = try #require(data["events"] as? [[String: Any]])
            if change == .duplicateEvents { try events.append(#require(events.first)) }
            if change == .malformedEvent { events[0]["at"] = "not-a-date" }
            if change == .fractionalEvent { events[0]["at"] = "2030-01-01T01:02:03.123456Z" }
            if change == .missingEmployeeID { events[0].removeValue(forKey: "employeeId") }
            if change == .missingEmployeeName { events[0].removeValue(forKey: "employeeName") }
            if change == .missingNote { events[events.count - 1].removeValue(forKey: "note") }
            data["events"] = events
        }
        envelope["data"] = data
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

@Suite("Selected task links and recorded asset custody wire reads")
struct WorkRecordReadTests {
    private func api(_ signed: SignedIn, _ change: RecordReplyWire.Change) -> LiveAPI {
        LiveAPI(serverURL: signed.api.serverURL, network: signed.api.network, authorization: signed.api.authorization,
                transport: RecordReplyWire(server: signed.server, change: change))
    }

    @Test func taskLinksKeepVisibleUnavailableAndNoneDistinctAndDoNotExposeAForeignTask() async throws {
        let server = PreviewServer(enabling: ["tasks"])
        let owner = try await SignedIn(.owner, server: server)
        let tasks = try await owner.api.tasks(owner.scope, .open).get()
        let linked = try #require(tasks.first { $0.title == "Send the sample report" })
        let unavailable = try #require(tasks.first { $0.title == "Call the sample supplier" })
        let unlinked = try #require(tasks.first { $0.title == "Plan the sample offsite" })
        let first = try await owner.api.taskLinks(owner.scope, for: linked).get()
        #expect(first.taskID == linked.id && first.version == linked.version)
        let employee = try #require(first.people.first)
        #expect(employee.name == "Mona Sample" && first.entity == .visible(kind: .employee, id: employee.id))
        let second = try await owner.api.taskLinks(owner.scope, for: unavailable).get()
        let third = try await owner.api.taskLinks(owner.scope, for: unlinked).get()
        #expect(second.entity == .unavailable && third.entity == .none && second.people.isEmpty && third.people.isEmpty)
        let lead = try await SignedIn(.lead, server: server)
        #expect(await lead.api.taskLinks(lead.scope, for: linked) == .failure(APIProblem(.notFound)))
        #expect(await server.writeKeys.isEmpty)
    }

    @Test func taskLinkEchoAndMalformedRowsAreNotPublished() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["tasks"]))
        let tasks = try await signed.api.tasks(signed.scope, .open).get()
        let selected = try #require(tasks.first { $0.title == "Send the sample report" })
        for change in [RecordReplyWire.Change.wrongTask, .duplicatePeople, .falseTask] {
            #expect(await api(signed, change)
                .taskLinks(signed.scope, for: selected) == .failure(APIProblem(.unreachable)))
        }
        #expect(await api(signed, .changedTask)
            .taskLinks(signed.scope, for: selected) == .failure(APIProblem(.conflict)))
        // Even a malformed, extra identifier on an unavailable variant can never enter our visible entity model.
        switch await api(signed, .hiddenExtraID).taskLinks(signed.scope, for: selected) {
        case let .success(hidden): #expect(hidden.entity == .unavailable)
        case let .failure(problem): #expect(problem.kind == .unreachable)
        }
    }

    @Test func custodyUsesExactFractionalStampAndConsumedPagesWithNullableFacts() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["assets"]))
        let assets = try await signed.api.assets(signed.scope, status: nil).get().assets
        let phone = try #require(assets.first { $0.code == "PH-001" })
        let laptop = try #require(assets.first { $0.code == "LT-001" })
        let first = try await signed.api.assetCustodyEvents(signed.scope, for: phone, limit: 1).get()
        #expect(first.assetID == phone.id && first.stamp == phone.stamp && phone.stamp.hasSuffix(".123456Z"))
        #expect(first.offset == 0 && first.limit == 1 && first.nextOffset == 1 && first.events.count == 1)
        let note = try #require(first.events.first)
        #expect(note.kind == .note && note.note == "Synthetic custody note" && note.employeeID == nil && note
            .employeeName == nil)
        let next = try await signed.api.assetCustodyEvents(signed.scope, for: phone, offset: 1, limit: 1).get()
        let issued = try #require(next.events.first)
        #expect(next.nextOffset == nil && issued.kind == .issued && issued.employeeName == "Mona Sample" && issued
            .note == nil)
        let empty = try await signed.api.assetCustodyEvents(signed.scope, for: laptop).get()
        #expect(empty.events.isEmpty && empty.nextOffset == nil)
        #expect(await signed.server.writeKeys.isEmpty)
    }

    @Test func requiredCustodyNullableFactsCannotBeOmitted() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["assets"]))
        let assets = try await signed.api.assets(signed.scope, status: nil).get().assets
        let phone = try #require(assets.first { $0.code == "PH-001" })
        // These exact fields are explicitly null in the real recorded preview page.
        for change in [RecordReplyWire.Change.missingNext, .missingEmployeeID, .missingEmployeeName, .missingNote] {
            #expect(await api(signed, change)
                .assetCustodyEvents(signed.scope, for: phone) == .failure(APIProblem(.unreachable)))
        }
    }

    @Test func wrongCustodyIdentityOffsetLimitAndEventFactsFailClosed() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: ["assets"]))
        let assets = try await signed.api.assets(signed.scope, status: nil).get().assets
        let phone = try #require(assets.first { $0.code == "PH-001" })
        for change in [
            RecordReplyWire.Change.wrongAsset,
            .wrongOffset,
            .wrongLimit,
            .wrongNext,
            .duplicateEvents,
            .malformedEvent,
        ] {
            #expect(await api(signed, change)
                .assetCustodyEvents(signed.scope, for: phone) == .failure(APIProblem(.unreachable)))
        }
        #expect(await api(signed, .changedStamp)
            .assetCustodyEvents(signed.scope, for: phone) == .failure(APIProblem(.conflict)))
        let fractional = try await api(signed, .fractionalEvent).assetCustodyEvents(signed.scope, for: phone).get()
        #expect(fractional.events.first?.at == ServerDate.instant("2030-01-01T01:02:03.123456Z"))
        let before = await signed.server.requests
        #expect(await signed.api
            .assetCustodyEvents(signed.scope, for: phone, offset: -1) == .failure(APIProblem(.invalid)))
        #expect(await signed.api
            .assetCustodyEvents(signed.scope, for: phone, limit: 101) == .failure(APIProblem(.invalid)))
        #expect(await signed.server.requests == before)
    }
}
