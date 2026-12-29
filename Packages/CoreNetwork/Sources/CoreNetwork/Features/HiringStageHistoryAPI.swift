import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Only the recorded stage events, never a stage change or an implied email receipt.
public struct HiringStageEvent: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let from: HiringStage?
    public let to: HiringStage
    public let at: Date
}

public struct HiringStageHistoryPage: Equatable, Sendable {
    public let applicationID: UUID
    public let candidateID: UUID
    public let roleID: UUID
    public let events: [HiringStageEvent]
    public let offset: Int
    public let limit: Int
    public let nextOffset: Int?
}

public extension LiveAPI {
    /// Only the stage-history page needs this stricter proof of a currently active parent.
    /// Retain the established generated detail mapping and the original caller/transport.
    func stageHistoryCandidate(_ scope: SessionScope, id: UUID) async -> Result<HiringCandidateDetail, APIProblem> {
        let checked = LiveAPI(
            serverURL: serverURL, network: network, authorization: authorization,
            transport: StageHistoryReadTransport(base: transport)
        )
        return await checked.hiringCandidate(scope, id: id)
    }

    func applicationStageEvents(
        _ scope: SessionScope, application: UUID, candidate: UUID, role: UUID,
        limit: Int = 50, offset: Int = 0
    ) async -> Result<HiringStageHistoryPage, APIProblem> {
        guard (1 ... 100).contains(limit), (0 ... 100_000).contains(offset)
        else { return .failure(APIProblem(.invalid)) }
        let checked = LiveAPI(
            serverURL: serverURL, network: network, authorization: authorization,
            transport: StageHistoryReadTransport(base: transport)
        )
        return await checked.read(scope) { client in
            let payload = try await client.getHiringApplicationsIdStageevents(
                path: .init(id: application.uuidString.lowercased()),
                query: .init(limit: limit, offset: offset)
            ).ok.body.json
            let data = payload.data
            guard payload.ok, try AttendanceWire.id(data.applicationId) == application,
                  try AttendanceWire.id(data.candidateId) == candidate,
                  try AttendanceWire.id(data.roleId) == role,
                  data.page.offset == offset, data.page.limit == limit, data.events.count <= limit
            else { throw APIProblem(.unreachable) }
            let events = try data.events.map { row in
                let from = try row.fromStage.map(Self.recordedStage)
                guard let at = ServerDate.instant(row.at) else { throw APIProblem(.unreachable) }
                return try HiringStageEvent(
                    id: AttendanceWire.id(row.id), from: from, to: Self.recordedStage(row.toStage), at: at
                )
            }
            guard Set(events.map(\.id)).count == events.count,
                  zip(events, events.dropFirst()).allSatisfy({ $0.0.at >= $0.1.at })
            else { throw APIProblem(.unreachable) }
            if let next = data.page.nextOffset {
                guard !events.isEmpty, next == offset + events.count, next <= 100_000
                else { throw APIProblem(.unreachable) }
            }
            return HiringStageHistoryPage(
                applicationID: application, candidateID: candidate, roleID: role, events: events,
                offset: offset, limit: limit, nextOffset: data.page.nextOffset
            )
        }
    }

    private static func recordedStage(_ value: String) throws -> HiringStage {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw APIProblem(.unreachable) }
        return HiringStage(value)
    }
}

/// Generated nullable fields cannot distinguish missing keys from a real recorded null.
private struct StageHistoryReadTransport: ClientTransport {
    let base: any ClientTransport

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await base.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard response.status.code == 200,
              operationID == "getHiringApplicationsIdStageevents" || operationID == "getHiringCandidate"
        else { return (response, content) }
        guard let content else { throw APIProblem(.unreachable) }
        let bytes = try await Data(collecting: content, upTo: 256 * 1024)
        guard let envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              envelope["ok"] as? Bool == true, let data = envelope["data"] as? [String: Any]
        else { throw APIProblem(.unreachable) }
        if operationID == "getHiringCandidate" {
            guard let candidate = data["candidate"] as? [String: Any],
                  let applications = data["applications"] as? [[String: Any]],
                  Self.hasArchiveFact(candidate), applications.allSatisfy(Self.hasArchiveFact)
            else { throw APIProblem(.unreachable) }
            return (response, HTTPBody(bytes))
        }
        guard Set(data.keys) == ["applicationId", "candidateId", "roleId", "events", "page"],
              let page = data["page"] as? [String: Any],
              Set(page.keys) == ["offset", "limit", "nextOffset"],
              let events = data["events"] as? [[String: Any]],
              events.allSatisfy({ Set($0.keys) == ["id", "fromStage", "toStage", "at"] })
        else { throw APIProblem(.unreachable) }
        return (response, HTTPBody(bytes))
    }

    /// A missing archive fact does not prove that the selected record remains active.
    private static func hasArchiveFact(_ row: [String: Any]) -> Bool {
        guard let fact = row["archivedAt"] else { return false }
        if fact is NSNull { return true }
        guard let text = fact as? String else { return false }
        return ServerDate.instant(text) != nil
    }
}
