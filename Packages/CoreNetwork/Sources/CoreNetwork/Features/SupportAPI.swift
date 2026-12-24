import CoreAuth
import Foundation

public struct SupportTicket: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let subject: String
    public let body: String
    public let kind: String
    public let severity: String
    public let status: String
    public let createdAt: Date
}

public struct SupportTicketPage: Sendable, Equatable {
    public let tickets: [SupportTicket]
    /// The person may see the whole company's tickets, not only their own.
    public let canViewAll: Bool
    public let hasMore: Bool

    public init(tickets: [SupportTicket], canViewAll: Bool, hasMore: Bool) {
        self.tickets = tickets
        self.canViewAll = canViewAll
        self.hasMore = hasMore
    }
}

public enum SupportKind: String, Sendable, CaseIterable {
    case bug, question, access, billing, product, other
}

public enum SupportSeverity: String, Sendable, CaseIterable {
    case low, normal, high, urgent
}

public struct SupportRequest: Sendable, Equatable {
    public let subject: String
    public let body: String
    public let kind: SupportKind
    public let severity: SupportSeverity

    public init(subject: String, body: String, kind: SupportKind, severity: SupportSeverity) {
        self.subject = subject
        self.body = body
        self.kind = kind
        self.severity = severity
    }
}

public extension LiveAPI {
    func supportTickets(_ scope: SessionScope, offset: Int) async -> Result<SupportTicketPage, APIProblem> {
        await read(scope) { client in
            let data = try await client.listSupportTickets(query: .init(limit: 50, offset: offset))
                .ok.body.json.data
            let tickets = try data.tickets.map { item in
                try SupportTicket(
                    id: AttendanceWire.id(item.id), subject: item.subject, body: item.body, kind: item.kind,
                    severity: item.severity, status: item.status,
                    createdAt: AttendanceWire.instant(item.createdAt)
                )
            }
            return SupportTicketPage(tickets: tickets, canViewAll: data.canViewAll, hasMore: tickets.count == 50)
        }
    }

    func createSupportTicket(_ scope: SessionScope, _ request: SupportRequest) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            typealias Body = Components.Schemas.CreateSupportTicketRequest
            guard let kind = Body.kindPayload(rawValue: request.kind.rawValue),
                  let severity = Body.severityPayload(rawValue: request.severity.rawValue)
            else { throw APIProblem(.invalid) }
            let data = try await client.createSupportTicket(
                headers: .init(Idempotency_hyphen_Key: key),
                body: .json(.init(
                    subject: request.subject, body: request.body, kind: kind, severity: severity
                ))
            ).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }
}
