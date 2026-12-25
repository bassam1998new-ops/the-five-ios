import CoreAuth
import Foundation

public struct NewProjectMember: Sendable, Equatable {
    public let employeeID: UUID
    public let role: String?

    public init(employeeID: UUID, role: String?) {
        self.employeeID = employeeID
        self.role = role
    }
}

public extension LiveAPI {
    func addProjectMember(
        _ scope: SessionScope, key: UUID, project: UUID, _ member: NewProjectMember
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.postProjectsIdMembers(
                path: .init(id: project.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(employeeId: member.employeeID.uuidString.lowercased(), role: member.role))
            ).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func removeProjectMember(
        _ scope: SessionScope, key: UUID, project: UUID, member: UUID
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.deleteProjectsIdMembersMemberId(
                path: .init(id: project.uuidString.lowercased(), memberId: member.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }
}
