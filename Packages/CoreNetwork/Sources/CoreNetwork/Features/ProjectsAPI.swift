import CoreAuth
import Foundation

public enum ProjectStatus: Sendable, Equatable, Hashable {
    case active, onHold, done
    case other(String)

    public static let known: [ProjectStatus] = [.active, .onHold, .done]

    init(_ text: String) {
        self = Self.known.first { $0.wireValue == text } ?? .other(text)
    }

    public var wireValue: String {
        switch self {
        case .active: "active"
        case .onHold: "on_hold"
        case .done: "done"
        case let .other(text): text
        }
    }
}

public struct Project: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let status: ProjectStatus
    public let startDay: String?
    public let dueDay: String?
    /// The server's change stamp, sent back so an older view cannot overwrite a newer one.
    public let stamp: String
}

public struct ProjectList: Sendable, Equatable {
    public let projects: [Project]
    public let canManage: Bool
}

public struct ProjectMember: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let employeeID: UUID
    public let role: String?
    public let startDay: String?
    public let endDay: String?
}

public struct ProjectDetail: Sendable, Equatable {
    public let project: Project
    public let members: [ProjectMember]
    public let canManage: Bool
    /// People may be put on the project and taken off it.
    public let canChangeMembers: Bool
}

public struct ProjectFields: Sendable, Equatable {
    public let name: String
    public let status: ProjectStatus
    public let startDay: String?
    public let dueDay: String?

    public init(name: String, status: ProjectStatus, startDay: String?, dueDay: String?) {
        self.name = name
        self.status = status
        self.startDay = startDay
        self.dueDay = dueDay
    }
}

public extension LiveAPI {
    func projects(_ scope: SessionScope, status: ProjectStatus?) async -> Result<ProjectList, APIProblem> {
        await read(scope) { client in
            let filter: Operations.listProjects.Input.Query.statusPayload =
                switch status {
                case .active: .active
                case .onHold: .on_hold
                case .done: .done
                case .other, nil: .all
                }
            let data = try await client.listProjects(query: .init(status: filter)).ok.body.json.data
            let items = try data.projects.map { item in
                try Project(
                    id: AttendanceWire.id(item.id), name: item.name, status: ProjectStatus(item.status.rawValue),
                    startDay: WorkToolsWire.day(ifPresent: item.startDate),
                    dueDay: WorkToolsWire.day(ifPresent: item.dueDate), stamp: item.updatedAt
                )
            }
            return ProjectList(projects: items, canManage: data.canManage)
        }
    }

    func project(_ scope: SessionScope, id: UUID) async -> Result<ProjectDetail, APIProblem> {
        await read(scope) { client in
            let data = try await client.getProject(path: .init(id: id.uuidString.lowercased())).ok.body.json.data
            let project = try Project(
                id: AttendanceWire.id(data.id), name: data.name, status: ProjectStatus(data.status.rawValue),
                startDay: WorkToolsWire.day(ifPresent: data.startDate),
                dueDay: WorkToolsWire.day(ifPresent: data.dueDate), stamp: data.updatedAt
            )
            guard project.id == id else { throw APIProblem(.unreachable) }
            let members = try data.members.map { member in
                try ProjectMember(
                    id: AttendanceWire.id(member.id), employeeID: AttendanceWire.id(member.employeeId),
                    role: WorkToolsWire.text(member.role),
                    startDay: WorkToolsWire.day(ifPresent: member.startDate),
                    endDay: WorkToolsWire.day(ifPresent: member.endDate)
                )
            }
            return ProjectDetail(
                project: project, members: members, canManage: data.canManage,
                canChangeMembers: data.canChangeMembers ?? false
            )
        }
    }

    func createProject(_ scope: SessionScope, key: UUID = UUID(),
                       _ fields: ProjectFields) async -> Result<UUID, APIProblem>
    {
        await write(scope, key: key) { client, key in
            let status: Components.Schemas.CreateProjectRequest.statusPayload =
                switch fields.status {
                case .onHold: .on_hold
                case .done: .done
                default: .active
                }
            let data = try await client.createProject(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                name: fields.name, status: status, startDate: fields.startDay, dueDate: fields.dueDay
            ))).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    /// `stamp` is the one the person was looking at; a newer project is refused with a conflict.
    func updateProject(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, stamp: String, _ fields: ProjectFields
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let status: Components.Schemas.UpdateProjectRequest.statusPayload? =
                switch fields.status {
                case .active: .active
                case .onHold: .on_hold
                case .done: .done
                case .other: nil
                }
            let dates = ["startDate": fields.startDay, "dueDate": fields.dueDay]
            let data = try await ExplicitNull.sending(Set(dates.filter { $0.value == nil }.keys)) {
                try await client.updateProject(
                    path: .init(id: id.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                        name: fields.name, status: status, startDate: fields.startDay, dueDate: fields.dueDay,
                        expectedUpdatedAt: stamp
                    ))
                ).ok.body.json.data
            }
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }

    func archiveProject(_ scope: SessionScope, key: UUID = UUID(), id: UUID,
                        stamp: String) async -> Result<UUID, APIProblem>
    {
        await write(scope, key: key) { client, key in
            let data = try await client.updateProject(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                    archived: true,
                    expectedUpdatedAt: stamp
                ))
            ).ok.body.json.data
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }
}
