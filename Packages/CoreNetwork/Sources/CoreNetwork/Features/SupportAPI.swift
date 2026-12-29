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

public struct SupportMessage: Sendable, Equatable {
    public let isMine: Bool
    public let text: String
    public let sentAt: Date
}

/// One of the person's own cases with what was said on it, oldest first.
public struct SupportThread: Sendable, Equatable {
    public let ticket: SupportTicket
    public let messages: [SupportMessage]
}

public enum SupportKind: String, Sendable, CaseIterable {
    case bug, improvement, question
}

public enum SupportSeverity: String, Sendable, CaseIterable {
    case low, normal, high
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
            let response = try await client.listSupportTickets(query: .init(limit: 50, offset: offset))
                .ok.body.json
            let data = response.data
            guard response.ok, offset >= 0, data.tickets.count <= 50,
                  let reporter = UUID(uuidString: scope.userID) else { throw APIProblem(.unreachable) }
            let tickets = try data.tickets.map { item in
                let rowReporter = try item.reporterId.map(employeeUUID)
                guard data.canViewAll || rowReporter == reporter else { throw APIProblem(.unreachable) }
                _ = try item.assigneeId.map(employeeUUID)
                _ = try employeeInstant(item.updatedAt)
                return try SupportTicket(
                    id: AttendanceWire.id(item.id), subject: employeeText(item.subject), body: item.body,
                    kind: employeeText(item.kind), severity: employeeText(item.severity),
                    status: employeeText(item.status),
                    createdAt: AttendanceWire.instant(item.createdAt)
                )
            }
            guard Set(tickets.map(\.id)).count == tickets.count,
                  zip(tickets, tickets.dropFirst()).allSatisfy({ $0.createdAt >= $1.createdAt })
            else { throw APIProblem(.unreachable) }
            return SupportTicketPage(tickets: tickets, canViewAll: data.canViewAll, hasMore: tickets.count == 50)
        }
    }

    /// Only the person who reported a case may read its thread. Anyone else gets `.notFound`.
    func supportThread(_ scope: SessionScope, id: UUID) async -> Result<SupportThread, APIProblem> {
        await read(scope) { client in
            let response = try await client.getSupportTicketsId(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json
            let data = response.data
            let item = data.ticket
            guard response.ok, try AttendanceWire.id(item.id) == id,
                  let reporter = UUID(uuidString: scope.userID),
                  try item.reporterId.map(employeeUUID) == reporter, data.messages.count <= 5000
            else { throw APIProblem(.unreachable) }
            _ = try item.assigneeId.map(employeeUUID)
            _ = try employeeInstant(item.updatedAt)
            let messageIDs = try data.messages.map { try employeeUUID($0.id) }
            let messages = try data.messages.map {
                try SupportMessage(isMine: $0.from == .you, text: $0.body, sentAt: employeeInstant($0.createdAt))
            }
            guard Set(messageIDs).count == messageIDs.count,
                  zip(messages, messages.dropFirst()).allSatisfy({ $0.sentAt <= $1.sentAt })
            else { throw APIProblem(.unreachable) }
            return try SupportThread(
                ticket: SupportTicket(
                    id: id, subject: employeeText(item.subject), body: item.body,
                    kind: employeeText(item.kind), severity: employeeText(item.severity),
                    status: employeeText(item.status),
                    createdAt: AttendanceWire.instant(item.createdAt)
                ),
                messages: messages
            )
        }
    }

    /// A reply on a resolved or closed case reopens it.
    func replyToSupport(_ scope: SessionScope, key: UUID, id: UUID, text: String) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postSupportTicketsIdReplies(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(body: text))
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func createSupportTicket(
        _ scope: SessionScope, key: UUID, _ request: SupportRequest
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.createSupportTicket(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    subject: request.subject, body: request.body, kind: request.kind.rawValue,
                    severity: request.severity.rawValue
                ))
            ).created.body.json
            let data = response.data
            // A full creation receipt must describe this exact submitted ticket, not another visible case.
            guard response.ok, let reporter = UUID(uuidString: scope.userID),
                  try data.reporterId.map(employeeUUID) == reporter,
                  data.subject == request.subject, data.body == request.body,
                  data.kind == request.kind.rawValue, data.severity == request.severity.rawValue
            else { throw APIProblem(.outcomeUnknown) }
            return try AttendanceWire.id(data.id)
        }
    }
}
