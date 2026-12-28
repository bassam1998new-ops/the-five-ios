import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public struct AssetCustodyEvent: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable {
        case issued, returned, retired, note
    }

    public let id: UUID
    public let kind: Kind
    public let employeeID: UUID?
    public let employeeName: String?
    public let note: String?
    public let at: Date
}

public struct AssetCustodyPage: Sendable, Equatable {
    public let assetID: UUID
    public let stamp: String
    public let events: [AssetCustodyEvent]
    public let offset: Int
    public let limit: Int
    public let nextOffset: Int?
}

public extension LiveAPI {
    /// A page of recorded events, not a reconstruction from the asset's current assignment fields.
    func assetCustodyEvents(
        _ scope: SessionScope, for asset: Asset, offset: Int = 0, limit: Int = 100
    ) async -> Result<AssetCustodyPage, APIProblem> {
        guard (0 ... 100_000).contains(offset), (1 ... 100).contains(limit), ServerDate.instant(asset.stamp) != nil
        else { return .failure(APIProblem(.invalid)) }
        let checked = LiveAPI(
            serverURL: serverURL, network: network, authorization: authorization,
            transport: AssetCustodyReadTransport(base: transport)
        )
        return await checked.read(scope) { client in
            let response = try await client.getAssetsIdEvents(
                path: .init(id: asset.id.uuidString.lowercased()), query: .init(limit: limit, offset: offset)
            ).ok.body.json
            let data = response.data
            guard response.ok, try AttendanceWire.id(data.assetId) == asset.id,
                  data.page.offset == offset, data.page.limit == limit, data.events.count <= limit
            else { throw APIProblem(.unreachable) }
            // The exact raw stamp was selected from the asset register. A Date comparison can
            // round fractional seconds and cannot establish that this is the same record version.
            guard data.assetUpdatedAt == asset.stamp else { throw APIProblem(.conflict) }
            let consumed = offset + data.events.count
            if let next = data.page.nextOffset {
                guard next == consumed, next > offset, next <= 100_000 else { throw APIProblem(.unreachable) }
            }
            let events = try data.events.map { event in
                guard let kind = AssetCustodyEvent.Kind(rawValue: event.kind.rawValue),
                      event.employeeId != nil || event.employeeName == nil
                else { throw APIProblem(.unreachable) }
                return try AssetCustodyEvent(
                    id: AttendanceWire.id(event.id), kind: kind,
                    employeeID: event.employeeId.map(AttendanceWire.id),
                    employeeName: WorkToolsWire.text(event.employeeName), note: event.note,
                    at: AttendanceWire.instant(event.at)
                )
            }
            guard Set(events.map(\.id)).count == events.count,
                  zip(events, events.dropFirst()).allSatisfy({ $0.0.at >= $0.1.at })
            else { throw APIProblem(.unreachable) }
            return AssetCustodyPage(
                assetID: asset.id, stamp: asset.stamp, events: events, offset: offset, limit: limit,
                nextOffset: data.page.nextOffset
            )
        }
    }
}

/// A missing required nullable fact is not a recorded null, including the page's end marker.
private struct AssetCustodyReadTransport: ClientTransport {
    let base: any ClientTransport

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await base.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard operationID == "getAssetsIdEvents", response.status.code == 200
        else { return (response, content) }
        guard let content else { throw APIProblem(.unreachable) }
        let bytes = try await Data(collecting: content, upTo: 256 * 1024)
        guard let envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let data = envelope["data"] as? [String: Any],
              Set(data.keys) == ["assetId", "assetUpdatedAt", "events", "page"],
              let page = data["page"] as? [String: Any],
              Set(page.keys) == ["offset", "limit", "nextOffset"],
              let events = data["events"] as? [[String: Any]],
              events.allSatisfy({ Set($0.keys) == ["id", "kind", "employeeId", "employeeName", "note", "at"] })
        else { throw APIProblem(.unreachable) }
        return (response, HTTPBody(bytes))
    }
}
