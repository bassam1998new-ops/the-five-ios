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
    /// `HH:mm` in `dueZone`. A task without a zone is read at the workplace.
    public let dueTime: String?
    public let dueZone: String?
    public let doneAt: Date?
    public let version: Int

    public var isDone: Bool {
        doneAt != nil
    }
}

/// What a person typed. A nil day or time, or empty notes, means the task has none.
public struct TaskFields: Sendable, Equatable {
    public let title: String
    public let notes: String
    public let priority: TaskPriority
    public let dueDay: String?
    public let dueTime: String?
    /// The zone the day and time are read in. Nil is the workplace zone.
    public let dueZone: String?

    public init(
        title: String, notes: String, priority: TaskPriority, dueDay: String?, dueTime: String?,
        dueZone: String? = nil
    ) {
        self.title = title
        self.notes = notes
        self.priority = priority
        self.dueDay = dueDay
        self.dueTime = dueTime
        self.dueZone = dueZone
    }

    var instant: Date? {
        guard let dueDay, let dueTime else { return nil }
        let zone = dueZone.map(TimeZone.init(identifier:)) ?? WorkplaceTime.zone
        return zone.flatMap { WorkplaceTime.instant(day: dueDay, clock: dueTime, in: $0) }
    }

    var wireZone: String? {
        dueDay == nil ? nil : dueZone ?? WorkplaceTime.zone.identifier
    }

    /// What an edit has to empty on the server.
    var emptied: Set<String> {
        var names: Set<String> = notes.isEmpty ? ["notes"] : []
        if dueDay == nil {
            names.formUnion(["dueAt", "dueLocalDate", "dueLocalTime", "dueTimeZone"])
        } else if dueTime == nil {
            names.formUnion(["dueAt", "dueLocalTime"])
        }
        return names
    }
}

public enum TaskListStatus: String, Sendable {
    case open, done
}

public enum TaskLinkedEntity: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case employee, candidate, role, application
    }

    case none, unavailable
    case visible(kind: Kind, id: UUID)
}

public struct TaskLinkedPerson: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
}

/// Only the links returned for the exact caller-visible version of a task.
public struct TaskLinkRecord: Sendable, Equatable {
    public let taskID: UUID
    public let version: Int
    public let entity: TaskLinkedEntity
    public let people: [TaskLinkedPerson]
}

public struct TaskReadPage: Sendable, Equatable {
    public let tasks: [WorkTask]
    /// The server gives no total. A full page means another explicit answer is needed.
    public let nextOffset: Int?
}

public extension LiveAPI {
    func taskPage(
        _ scope: SessionScope, _ status: TaskListStatus, offset: Int = 0
    ) async -> Result<TaskReadPage, APIProblem> {
        guard offset >= 0, offset <= Int.max - 100 else { return .failure(APIProblem(.invalid)) }
        return await read(scope) { client in
            let data = try await client.listTasks(
                query: .init(status: status == .open ? .open : .done, limit: 100, offset: offset)
            ).ok.body.json.data
            guard data.tasks.count <= 100 else { throw APIProblem(.unreachable) }
            let tasks = try data.tasks.map { item in
                let due = try TasksWire.due(
                    day: item.dueLocalDate, clock: item.dueLocalTime, instant: item.dueAt, zone: item.dueTimeZone
                )
                return try WorkTask(
                    id: AttendanceWire.id(item.id), ownerID: AttendanceWire.id(item.ownerId), title: item.title,
                    notes: WorkToolsWire.text(item.notes), priority: TaskPriority(item.priority.rawValue),
                    dueDay: due.day, dueTime: due.clock, dueZone: item.dueTimeZone,
                    doneAt: AttendanceWire.instant(ifPresent: item.doneAt), version: item.version
                )
            }
            guard Set(tasks.map(\.id)).count == tasks.count,
                  tasks.allSatisfy({ $0.isDone == (status == .done) })
            else {
                throw APIProblem(.unreachable)
            }
            return TaskReadPage(tasks: tasks, nextOffset: tasks.count == 100 ? offset + 100 : nil)
        }
    }

    func taskLinks(_ scope: SessionScope, for task: WorkTask) async -> Result<TaskLinkRecord, APIProblem> {
        guard (0 ... 9_007_199_254_740_991).contains(task.version) else { return .failure(APIProblem(.invalid)) }
        return await read(scope) { client in
            let response = try await client.getTasksIdLinks(path: .init(id: task.id.uuidString.lowercased())).ok.body
                .json
            let data = response.data
            guard response.ok, try AttendanceWire.id(data.taskId) == task.id, data.people.count <= 100 else {
                throw APIProblem(.unreachable)
            }
            guard data.taskVersion == task.version else { throw APIProblem(.conflict) }
            let entity: TaskLinkedEntity
            switch data.entity {
            case .case1: entity = .none
            case .case2: entity = .unavailable
            case let .case3(value):
                guard let kind = TaskLinkedEntity.Kind(rawValue: value.kind.rawValue) else {
                    throw APIProblem(.unreachable)
                }
                entity = try .visible(kind: kind, id: AttendanceWire.id(value.id))
            }
            let people = try data.people.map { person in
                guard WorkToolsWire.text(person.name) != nil else { throw APIProblem(.unreachable) }
                return try TaskLinkedPerson(id: AttendanceWire.id(person.employeeId), name: person.name)
            }
            guard Set(people.map(\.id)).count == people.count else { throw APIProblem(.unreachable) }
            return TaskLinkRecord(taskID: task.id, version: task.version, entity: entity, people: people)
        }
    }

    /// Legacy caller convenience. The native task page uses the explicit raw-offset window.
    func tasks(_ scope: SessionScope, _ status: TaskListStatus) async -> Result<[WorkTask], APIProblem> {
        var found: [WorkTask] = []
        var offset = 0
        var known = Set<UUID>()
        for _ in 0 ..< 10 {
            switch await taskPage(scope, status, offset: offset) {
            case let .success(page):
                found += page.tasks.filter { known.insert($0.id).inserted }
                guard let next = page.nextOffset else { return .success(found) }
                offset = next
            case let .failure(problem): return .failure(problem)
            }
        }
        // Never claim an incomplete bounded result is all of a person's tasks.
        return .failure(APIProblem(.unreachable))
    }

    func createTask(_ scope: SessionScope, key: UUID = UUID(), _ fields: TaskFields) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let priority: Components.Schemas.CreateTaskRequest.priorityPayload =
                switch fields.priority {
                case .low: .low
                case .high: .high
                default: .normal
                }
            let data = try await client.createTask(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                title: fields.title, notes: fields.notes.isEmpty ? nil : fields.notes, priority: priority,
                dueAt: fields.instant, dueLocalDate: fields.dueDay, dueLocalTime: fields.dueTime,
                dueTimeZone: fields.wireZone
            ))).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    /// `version` is the one the person was looking at; a newer task is refused with a conflict.
    func updateTask(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, version: Int, _ fields: TaskFields
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let priority: Components.Schemas.UpdateTaskRequest.priorityPayload? =
                switch fields.priority {
                case .low: .low
                case .normal: .normal
                case .high: .high
                case .other: nil
                }
            let data = try await ExplicitNull.sending(fields.emptied) {
                try await client.updateTask(
                    path: .init(id: id.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                        title: fields.title, notes: fields.notes.isEmpty ? nil : fields.notes, priority: priority,
                        dueAt: fields.instant, dueLocalDate: fields.dueDay, dueLocalTime: fields.dueTime,
                        dueTimeZone: fields.wireZone, expectedVersion: version
                    ))
                ).ok.body.json.data
            }
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }

    func setTaskDone(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, version: Int, done: Bool
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await client.updateTask(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(done: done, expectedVersion: version))
            ).ok.body.json.data
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }

    func archiveTask(_ scope: SessionScope, key: UUID = UUID(), id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await client.deleteTask(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key)
            ).ok.body.json.data
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }
}

enum TasksWire {
    /// An older task may carry only an instant; its day and time are then read in the task's zone.
    static func due(
        day: String?, clock: String?, instant: String?, zone: String?
    ) throws -> (day: String?, clock: String?) {
        if let day {
            return try (AttendanceWire.day(day), WorkToolsWire.clock(ifPresent: clock))
        }
        guard let date = try AttendanceWire.instant(ifPresent: instant) else { return (nil, nil) }
        let zone = WorkplaceTime.zone(named: zone)
        return (WorkplaceTime.day(of: date, in: zone), WorkplaceTime.clock(of: date, in: zone))
    }
}
