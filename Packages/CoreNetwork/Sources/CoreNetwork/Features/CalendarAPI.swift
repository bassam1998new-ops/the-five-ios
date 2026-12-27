import CoreAuth
import Foundation

public enum CalendarEventKind: Sendable, Equatable, Hashable {
    case video, phone, inPerson, other
    case unknown(String)

    public static let known: [CalendarEventKind] = [.video, .phone, .inPerson, .other]

    init(_ text: String) {
        self = Self.known.first { $0.wireValue == text } ?? .unknown(text)
    }

    public var wireValue: String {
        switch self {
        case .video: "video"
        case .phone: "phone"
        case .inPerson: "in_person"
        case .other: "other"
        case let .unknown(text): text
        }
    }
}

public enum CalendarEventStatus: Sendable, Equatable, Hashable {
    case proposed, booked, completed, cancelled
    case unknown(String)

    public static let known: [CalendarEventStatus] = [.proposed, .booked, .completed, .cancelled]

    init(_ text: String) {
        self = Self.known.first { $0.wireValue == text } ?? .unknown(text)
    }

    public var wireValue: String {
        switch self {
        case .proposed: "proposed"
        case .booked: "booked"
        case .completed: "completed"
        case .cancelled: "cancelled"
        case let .unknown(text): text
        }
    }
}

public struct CalendarEvent: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let kind: CalendarEventKind
    public let status: CalendarEventStatus
    public let start: Date?
    public let end: Date?
    public let place: String?
    public let candidateName: String?
    public let roleTitle: String?
    /// Set for a hiring interview, which is changed by the hiring steps and not here.
    public let applicationID: UUID?
    public let stamp: String
}

public struct CalendarRange: Sendable, Equatable {
    public let events: [CalendarEvent]
    public let canManage: Bool
    /// The server stops at a hundred events and offers no next page.
    public let isTruncated: Bool
}

public struct CalendarEventFields: Sendable, Equatable {
    public let title: String
    public let kind: CalendarEventKind
    public let start: Date
    public let end: Date
    public let place: String

    public init(title: String, kind: CalendarEventKind, start: Date, end: Date, place: String) {
        self.title = title
        self.kind = kind
        self.start = start
        self.end = end
        self.place = place
    }
}

public extension LiveAPI {
    /// A nil `status` asks for every status.
    func calendarEvents(
        _ scope: SessionScope, from: Date, to: Date, status: CalendarEventStatus? = nil
    ) async -> Result<CalendarRange, APIProblem> {
        await read(scope) { client in
            let data = try await client.listCalendarEvents(
                query: .init(
                    from: CalendarWire.text(from), to: CalendarWire.text(to), status: status?.wireValue, limit: 100
                )
            ).ok.body.json.data
            let events = try data.events.map { item in
                try CalendarEvent(
                    id: AttendanceWire.id(item.id), title: item.title, kind: CalendarEventKind(item.kind),
                    status: CalendarEventStatus(item.status),
                    start: AttendanceWire.instant(ifPresent: item.startsAt ?? item.bookedSlot),
                    end: AttendanceWire.instant(ifPresent: item.endsAt),
                    place: WorkToolsWire.text(item.locationOrLink),
                    candidateName: WorkToolsWire.text(item.candidateName),
                    roleTitle: WorkToolsWire.text(item.roleTitle),
                    applicationID: item.applicationId.map { try AttendanceWire.id($0) }, stamp: item.updatedAt
                )
            }
            return CalendarRange(events: events, canManage: data.canManage, isTruncated: events.count >= 100)
        }
    }

    func createCalendarEvent(_ scope: SessionScope, key: UUID = UUID(),
                             _ fields: CalendarEventFields) async -> Result<UUID, APIProblem>
    {
        await write(scope, key: key) { client, key in
            let kind: Components.Schemas.CreateCalendarEventRequest.kindPayload =
                switch fields.kind {
                case .video: .video
                case .phone: .phone
                case .inPerson: .in_person
                case .other, .unknown: .other
                }
            let data = try await client.createCalendarEvent(
                headers: .init(Idempotency_hyphen_Key: key),
                body: .json(.init(
                    title: fields.title, startsAt: CalendarWire.text(fields.start),
                    endsAt: CalendarWire.text(fields.end), kind: kind,
                    locationOrLink: fields.place.isEmpty ? nil : fields.place
                ))
            ).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    /// `status` is sent only when the person picked another one.
    func updateCalendarEvent(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, stamp: String,
        _ fields: CalendarEventFields, status: CalendarEventStatus?
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let kind: Components.Schemas.UpdateCalendarEventRequest.kindPayload? =
                switch fields.kind {
                case .video: .video
                case .phone: .phone
                case .inPerson: .in_person
                case .other: .other
                case .unknown: nil
                }
            let next = status.flatMap {
                Components.Schemas.UpdateCalendarEventRequest.statusPayload(rawValue: $0.wireValue)
            }
            let data = try await ExplicitNull.sending(fields.place.isEmpty ? ["locationOrLink"] : []) {
                try await client.updateCalendarEvent(
                    path: .init(id: id.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                        title: fields.title, startsAt: CalendarWire.text(fields.start),
                        endsAt: CalendarWire.text(fields.end), kind: kind, status: next,
                        locationOrLink: fields.place.isEmpty ? nil : fields.place, expectedUpdatedAt: stamp
                    ))
                ).ok.body.json.data
            }
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }

    func deleteCalendarEvent(_ scope: SessionScope, key: UUID = UUID(), id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await client.deleteCalendarEvent(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key)
            )
            .ok.body.json.data
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }
}

enum CalendarWire {
    /// An instant written with the workplace offset.
    static func text(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = WorkplaceTime.zone
        return formatter.string(from: date)
    }
}
