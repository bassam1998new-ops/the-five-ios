import CoreAuth
import Foundation

/// The values People forms offer, and whether this caller may add a person now.
public struct PeopleOptions: Sendable, Equatable {
    public let departments: [String]
    public let branches: [String]
    public let canAdd: Bool
}

/// The whole record as a form holds it. An empty text is an empty field.
public struct PersonDetails: Sendable, Equatable {
    public var name = ""
    public var email = ""
    public var phone = ""
    public var nationalID = ""
    public var code = ""
    public var jobTitle = ""
    public var department = ""
    public var branch = ""
    /// Calendar days as `yyyy-MM-dd`.
    public var startDate: String?
    public var birthDate: String?
    /// Kept as read; a new person has none.
    public var managerID: UUID?

    public init() {}

    public init(_ person: PersonRecord) {
        name = person.name
        email = person.email ?? ""
        phone = person.phone ?? ""
        nationalID = person.nationalID ?? ""
        code = person.code ?? ""
        jobTitle = person.title ?? ""
        department = person.department ?? ""
        branch = person.branch ?? ""
        startDate = person.startDate
        birthDate = person.birthDate
        managerID = person.managerID
    }
}

public extension LiveAPI {
    func peopleOptions(_ scope: SessionScope) async -> Result<PeopleOptions, APIProblem> {
        await read(scope) { client in
            let response = try await client.getPeopleOptions().ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let data = response.data
            return PeopleOptions(departments: data.departments, branches: data.branches, canAdd: data.canAdd)
        }
    }

    /// The key also names this one addition in the database, so a repeat never adds a second person.
    func addPerson(_ scope: SessionScope, key: UUID, _ person: PersonDetails) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.postPeople(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    name: person.name, email: peopleOptional(person.email), phone: peopleOptional(person.phone),
                    nationalId: peopleOptional(person.nationalID), code: peopleOptional(person.code),
                    department: peopleOptional(person.department), position: peopleOptional(person.jobTitle),
                    branch: peopleOptional(person.branch), startDate: person.startDate, birthDate: person.birthDate
                ))
            ).ok.body.json
            let data = response.data
            guard response.ok, data.orgId.lowercased() == scope.organizationID.lowercased()
            else { throw APIProblem(.unreachable) }
            return try employeeUUID(data.id)
        }
    }

    /// Saves the whole record. An empty text clears its field; a date or manager left out means none.
    func updatePersonDetails(
        _ scope: SessionScope, key: UUID, id: UUID, _ person: PersonDetails
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.patchPeopleIdDetails(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    name: person.name, email: person.email, phone: person.phone, nationalId: person.nationalID,
                    code: person.code, department: person.department, position: person.jobTitle,
                    branch: person.branch, startDate: person.startDate, birthDate: person.birthDate,
                    managerId: person.managerID?.uuidString.lowercased()
                ))
            ).ok.body.json
            guard response.ok, response.data.updated,
                  response.data.orgId.lowercased() == scope.organizationID.lowercased()
            else { throw APIProblem(.unreachable) }
            return id
        }
    }
}
