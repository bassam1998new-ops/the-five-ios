import CoreAuth
import Foundation

public struct AuditEntry: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    /// A code such as `payroll.run.review`. Never shown as it is.
    public let action: String
    public let entity: String?
    /// False for changes the system made itself.
    public let hasActor: Bool
    public let summary: String?
    public let at: Date
}

public struct AuditFilter: Sendable, Equatable {
    public var entity: String?
    public var action: String?

    public init(entity: String? = nil, action: String? = nil) {
        self.entity = entity
        self.action = action
    }
}

public struct AuditPage: Sendable, Equatable {
    public let entries: [AuditEntry]
    public let hasMore: Bool

    public init(entries: [AuditEntry], hasMore: Bool) {
        self.entries = entries
        self.hasMore = hasMore
    }
}

public extension LiveAPI {
    /// Newest first. `offset` counts the entries already shown.
    func auditTrail(
        _ scope: SessionScope, filter: AuditFilter = .init(), offset: Int = 0, limit: Int = 50
    ) async -> Result<AuditPage, APIProblem> {
        await read(scope) { client in
            let response = try await client.listAuditTrail(query: .init(
                limit: limit, offset: offset, action: filter.action, entity: filter.entity
            )).ok.body.json
            let data = response.data
            guard response.ok, data.offset == offset, data.items.count <= limit,
                  !data.hasMore || !data.items.isEmpty
            else { throw APIProblem(.unreachable) }
            let entries = try data.items.map { row in
                try AuditEntry(
                    id: employeeText(row.id), action: employeeText(row.action), entity: row.entity,
                    hasActor: row.actorId != nil, summary: row.summary, at: employeeInstant(row.at)
                )
            }
            guard Set(entries.map(\.id)).count == entries.count else { throw APIProblem(.unreachable) }
            return AuditPage(entries: entries, hasMore: data.hasMore)
        }
    }
}
