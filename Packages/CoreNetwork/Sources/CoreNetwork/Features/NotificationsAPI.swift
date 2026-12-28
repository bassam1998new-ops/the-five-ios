import CoreAuth
import Foundation

public struct NotificationItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let type: String
    public let title: String
    public let body: String?
    public let readAt: Date?
    public let createdAt: Date
    /// A website path, such as `/leave-mine?request=1`.
    public let targetSection: String?

    public var isUnread: Bool {
        readAt == nil
    }

    init(_ item: Components.Schemas.NotificationsResponse.dataPayload.itemsPayloadPayload) throws {
        guard let title = Optional(item.title).nonBlank, let created = ServerDate.instant(item.createdAt) else {
            throw APIProblem(.unreachable)
        }
        id = item.id
        type = item._type
        self.title = title
        body = item.body.nonBlank
        readAt = try ServerDate.optionalInstant(item.readAt)
        createdAt = created
        targetSection = item.targetSection.nonBlank
    }
}

public struct NotificationList: Sendable, Equatable {
    public let items: [NotificationItem]
    public let unreadCount: Int
}

public enum NotificationFilter: String, Sendable, Equatable, CaseIterable {
    case all
    case unread
}

public enum NotificationReadTarget: Sendable, Hashable {
    case one(id: String)
    case all
}

public struct NotificationReadReceipt: Sendable, Equatable {
    public let updatedCount: Int
    public let unreadCount: Int
}

public extension LiveAPI {
    /// The latest 50.
    func notifications(
        _ scope: SessionScope, filter: NotificationFilter
    ) async -> Result<NotificationList, APIProblem> {
        await read(scope) { client in
            let data = try await client.listNotifications(query: .init(filter: filter.rawValue)).ok.body.json.data
            guard data.unreadCount >= 0 else { throw APIProblem(.unreachable) }
            return try NotificationList(items: data.items.map(NotificationItem.init), unreadCount: data.unreadCount)
        }
    }

    func markNotificationsRead(
        _ scope: SessionScope, key: UUID, target: NotificationReadTarget
    ) async -> Result<NotificationReadReceipt, APIProblem> {
        let body: Components.Schemas.MarkNotificationsReadRequest = switch target {
        case let .one(id): .init(value1: .init(id: id))
        case .all: .init(value2: .init(all: true))
        }
        return await write(scope, key: key) { client, header in
            let data = try await client.markNotificationsRead(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(body)
            ).ok.body.json.data
            return NotificationReadReceipt(updatedCount: data.updatedCount, unreadCount: data.unreadCount)
        }
    }
}
