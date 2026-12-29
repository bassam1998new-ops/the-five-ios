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
    /// Newest first. `offset` counts the entries consumed from the server.
    func auditTrail(
        _ scope: SessionScope, filter: AuditFilter = .init(), offset: Int = 0, limit: Int = 50
    ) async -> Result<AuditPage, APIProblem> {
        await read(scope) { client in
            let response = try await client.listAuditTrail(query: .init(
                limit: limit, offset: offset, action: filter.action, entity: filter.entity
            )).ok.body.json
            let data = response.data
            guard response.ok, (1 ... 100).contains(limit), offset >= 0,
                  data.limit == limit, data.offset == offset, data.items.count <= limit,
                  !data.hasMore || data.items.count == limit
            else { throw APIProblem(.unreachable) }
            let action = filter.action?.trimmingCharacters(in: .whitespacesAndNewlines)
            let entity = filter.entity?.trimmingCharacters(in: .whitespacesAndNewlines)
            let entries = try data.items.map { row in
                guard action == nil || action == "" || row.action == action,
                      entity == nil || entity == "" || row.entity == entity
                else { throw APIProblem(.unreachable) }
                _ = try row.actorId.map(employeeUUID)
                _ = try row.entityId.map(employeeUUID)
                return try AuditEntry(
                    id: employeeUUID(row.id).uuidString.lowercased(), action: employeeText(row.action),
                    entity: row.entity,
                    hasActor: row.actorId != nil, summary: row.summary, at: employeeInstant(row.at)
                )
            }
            guard Set(entries.map(\.id)).count == entries.count,
                  zip(entries, entries.dropFirst()).allSatisfy({ $0.at >= $1.at })
            else { throw APIProblem(.unreachable) }
            return AuditPage(entries: entries, hasMore: data.hasMore)
        }
    }
}
