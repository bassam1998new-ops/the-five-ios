import CoreAuth
import Foundation

public enum SearchKind: String, Sendable, CaseIterable, Hashable {
    case people
    case tasks
    case projects
    case documents
    case support
}

/// One match. The server's web route is not kept: the app decides where a kind opens.
public struct SearchHit: Sendable, Equatable, Identifiable {
    public let kind: SearchKind
    public let id: UUID
    public let title: String
    public let subtitle: String?
}

public extension LiveAPI {
    /// `kinds` limits the search to what the app can open.
    func search(
        _ scope: SessionScope, text: String, kinds: [SearchKind], limit: Int
    ) async -> Result<[SearchHit], APIProblem> {
        await read(scope) { client in
            let query = Operations.globalSearch.Input.Query(
                q: text, kinds: kinds.map(\.rawValue).joined(separator: ","), limit: limit
            )
            let data = try await client.globalSearch(query: query).ok.body.json.data
            guard data.query == text else { throw APIProblem(.unreachable) }
            return try data.results.map { row in
                guard let kind = SearchKind(rawValue: row.kind.rawValue) else { throw APIProblem(.unreachable) }
                return try SearchHit(
                    kind: kind, id: employeeUUID(row.id), title: employeeText(row.title),
                    subtitle: peopleOptional(row.subtitle)
                )
            }
        }
    }
}
