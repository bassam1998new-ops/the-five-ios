import CoreAuth
import Foundation

/// The employment status as the server spells it. A new word is kept, never guessed.
public enum PersonStatus: Sendable, Equatable, Hashable {
    case active
    case onLeave
    case offboarded
    case other(String)

    init(_ text: String) {
        switch text {
        case "active": self = .active
        case "on_leave": self = .onLeave
        case "offboarded": self = .offboarded
        default: self = .other(text)
        }
    }
}

/// The only status filters the server offers.
public enum PeopleStatusFilter: String, Sendable, CaseIterable, Hashable {
    case all
    case active
    case offboarded
}

public struct PeopleQuery: Sendable, Equatable {
    public var search: String
    public var status: PeopleStatusFilter
    /// A department's name as the server spells it. Nil is every department.
    public var department: String?

    public init(search: String = "", status: PeopleStatusFilter = .all, department: String? = nil) {
        self.search = search
        self.status = status
        self.department = department
    }
}

public struct PersonSummary: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let title: String?
    public let department: String?
    public let branch: String?
    public let status: PersonStatus
    /// Calendar day as `yyyy-MM-dd`.
    public let startDate: String?
}

public struct PeoplePage: Sendable, Equatable {
    public var items: [PersonSummary]
    /// Everyone who matches, not only the rows already read.
    public var total: Int

    public init(items: [PersonSummary], total: Int) {
        self.items = items
        self.total = total
    }
}

public struct PersonRecord: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let email: String?
    public let phone: String?
    public let title: String?
    public let department: String?
    public let branch: String?
    public let code: String?
    public let status: PersonStatus
    public let startDate: String?
    public let endDate: String?
    public let managerID: UUID?
    public let managerName: String?
    /// The server's answer for this record and this person. Never derived from a permission.
    public let canEdit: Bool
}

/// Only what is set is sent. An empty text clears that field.
public struct PersonChange: Sendable, Equatable {
    public var phone: String?
    public var jobTitle: String?
    public var department: String?
    public var status: PersonStatus?

    public init(
        phone: String? = nil, jobTitle: String? = nil, department: String? = nil, status: PersonStatus? = nil
    ) {
        self.phone = phone
        self.jobTitle = jobTitle
        self.department = department
        self.status = status
    }
}

/// Text the server may leave out or leave blank.
func peopleOptional(_ text: String?) -> String? {
    guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    return trimmed
}

public extension LiveAPI {
    func people(
        _ scope: SessionScope, _ query: PeopleQuery, limit: Int, offset: Int
    ) async -> Result<PeoplePage, APIProblem> {
        await read(scope) { client in
            let status = Operations.listPeople.Input.Query.statusPayload(rawValue: query.status.rawValue)
            let input = Operations.listPeople.Input.Query(
                q: peopleOptional(query.search), department: query.department, status: status,
                limit: limit, offset: offset
            )
            let data = try await client.listPeople(query: input).ok.body.json.data
            let items = try data.items.map { row in
                try PersonSummary(
                    id: employeeUUID(row.id), name: employeeText(row.name), title: peopleOptional(row.title),
                    department: peopleOptional(row.department), branch: peopleOptional(row.branch),
                    status: PersonStatus(employeeText(row.status)), startDate: row.startDate.map(employeeDay)
                )
            }
            guard data.total >= offset + items.count || items.isEmpty, data.total >= 0 else {
                throw APIProblem(.unreachable)
            }
            return PeoplePage(items: items, total: data.total)
        }
    }

    /// The departments people are in. The server has no list of its own, so the directory is read through.
    func departments(_ scope: SessionScope) async -> Result<[String], APIProblem> {
        await read(scope) { client in
            var names: Set<String> = []
            for page in 0 ..< 50 {
                let data = try await client.listPeople(
                    query: .init(status: .all, limit: 100, offset: page * 100)
                ).ok.body.json.data
                names.formUnion(data.items.compactMap { peopleOptional($0.department) })
                if data.items.isEmpty || (page + 1) * 100 >= data.total {
                    break
                }
            }
            return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
    }

    func person(_ scope: SessionScope, id: UUID) async -> Result<PersonRecord, APIProblem> {
        await read(scope) { client in
            let row = try await client.getPersonRecord(path: .init(id: id.uuidString.lowercased())).ok.body.json.data
            guard try employeeUUID(row.id) == id else { throw APIProblem(.unreachable) }
            return try PersonRecord(
                id: id, name: employeeText(row.name), email: peopleOptional(row.email),
                phone: peopleOptional(row.phone), title: peopleOptional(row.title),
                department: peopleOptional(row.department), branch: peopleOptional(row.branch),
                code: peopleOptional(row.code), status: PersonStatus(employeeText(row.status)),
                startDate: row.startDate.map(employeeDay), endDate: row.endDate.map(employeeDay),
                managerID: row.managerId.map(employeeUUID), managerName: peopleOptional(row.managerName),
                canEdit: row.canEdit
            )
        }
    }

    /// Returns the id the server confirmed.
    func updatePerson(
        _ scope: SessionScope, key: UUID, id: UUID, _ change: PersonChange
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let status: Components.Schemas.UpdatePersonRequest.statusPayload? = switch change.status {
            case .active: .active
            case .onLeave: .on_leave
            case .offboarded: .offboarded
            case .other: throw APIProblem(.invalid)
            case nil: nil
            }
            let data = try await client.updatePersonRecord(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    phone: change.phone, jobTitle: change.jobTitle, department: change.department, status: status
                ))
            ).ok.body.json.data
            guard try employeeUUID(data.id) == id else { throw APIProblem(.unreachable) }
            return id
        }
    }
}
