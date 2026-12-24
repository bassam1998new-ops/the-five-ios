import CoreAuth
import Foundation

public enum TaskPriority: Sendable, Equatable, Hashable {
    case low, normal, high
    case other(String)

    public static let known: [TaskPriority] = [.low, .normal, .high]

    init(_ text: String) {
        switch text {
        case "low": self = .low
        case "normal": self = .normal
        case "high": self = .high
        default: self = .other(text)
        }
    }
}

public struct WorkTask: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let ownerID: UUID
    public let title: String
    public let notes: String?
    public let priority: TaskPriority
    public let dueDay: String?
    /// `HH:mm` in `dueZone`.
    public let dueTime: String?
    public let dueZone: String?
    public let doneAt: Date?
    public let version: Int

    public var isDone: Bool {
        doneAt != nil
    }
}

/// What a person typed. Nil fields are left as they are on the server.
public struct TaskFields: Sendable, Equatable {
    public let title: String
    public let notes: String
    public let priority: TaskPriority
    public let dueDay: String?
    public let dueTime: String?

    public init(title: String, notes: String, priority: TaskPriority, dueDay: String?, dueTime: String?) {
        self.title = title
        self.notes = notes
        self.priority = priority
        self.dueDay = dueDay
        self.dueTime = dueTime
    }

    var instant: Date? {
        guard let dueDay, let dueTime else { return nil }
        return WorkplaceTime.instant(day: dueDay, clock: dueTime)
    }
}

public enum TaskListStatus: String, Sendable {
    case open, done
}

public extension LiveAPI {
    /// The server pages in hundreds. Ten pages is far beyond one person's list.
    func tasks(_ scope: SessionScope, _ status: TaskListStatus) async -> Result<[WorkTask], APIProblem> {
        await read(scope) { client in
            var found: [WorkTask] = []
            for page in 0 ..< 10 {
                let data = try await client.listTasks(
                    query: .init(status: status == .open ? .open : .done, limit: 100, offset: page * 100)
                ).ok.body.json.data
                found += try data.tasks.map { item in
                    try WorkTask(
                        id: AttendanceWire.id(item.id), ownerID: AttendanceWire.id(item.ownerId), title: item.title,
                        notes: WorkToolsWire.text(item.notes), priority: TaskPriority(item.priority.rawValue),
                        dueDay: TasksWire.day(item.dueLocalDate, instant: item.dueAt),
                        dueTime: WorkToolsWire.clock(ifPresent: item.dueLocalTime), dueZone: item.dueTimeZone,
                        doneAt: AttendanceWire.instant(ifPresent: item.doneAt), version: item.version
                    )
                }
                if data.tasks.count < 100 {
                    break
                }
            }
            return found
        }
    }

    func createTask(_ scope: SessionScope, _ fields: TaskFields) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            let priority: Components.Schemas.CreateTaskRequest.priorityPayload =
                switch fields.priority {
                case .low: .low
                case .high: .high
                default: .normal
                }
            let data = try await client.createTask(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                title: fields.title, notes: fields.notes.isEmpty ? nil : fields.notes, priority: priority,
                dueAt: fields.instant, dueLocalDate: fields.dueDay, dueLocalTime: fields.dueTime,
                dueTimeZone: fields.dueDay == nil ? nil : WorkplaceTime.zone.identifier
            ))).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    /// `version` is the one the person was looking at; a newer task is refused with a conflict.
    func updateTask(
        _ scope: SessionScope, id: UUID, version: Int, _ fields: TaskFields
    ) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            let priority: Components.Schemas.UpdateTaskRequest.priorityPayload? =
                switch fields.priority {
                case .low: .low
                case .normal: .normal
                case .high: .high
                case .other: nil
                }
            let data = try await client.updateTask(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                    title: fields.title, notes: fields.notes, priority: priority, dueAt: fields.instant,
                    dueLocalDate: fields.dueDay, dueLocalTime: fields.dueTime,
                    dueTimeZone: fields.dueDay == nil ? nil : WorkplaceTime.zone.identifier,
                    expectedVersion: version
                ))
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func setTaskDone(_ scope: SessionScope, id: UUID, version: Int, done: Bool) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            let data = try await client.updateTask(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(done: done, expectedVersion: version))
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func archiveTask(_ scope: SessionScope, id: UUID) async -> Result<UUID, APIProblem> {
        await writeOnce(scope) { client, key in
            let data = try await client.deleteTask(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key)
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }
}

enum TasksWire {
    /// An older task may carry only an instant; its day is then the workplace day.
    static func day(_ local: String?, instant: String?) throws -> String? {
        if let local {
            return try AttendanceWire.day(local)
        }
        return try AttendanceWire.instant(ifPresent: instant).map { WorkplaceTime.day(of: $0) }
    }
}
