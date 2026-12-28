import CoreAuth
import Foundation

public extension LiveAPI {
    /// `search` matches the role's title only. A nil status means every role.
    func hiringRoles(
        _ scope: SessionScope, status: HiringRole.Status? = nil, search: String = "",
        limit: Int? = nil, offset: Int = 0
    ) async -> Result<HiringRoleList, APIProblem> {
        await read(scope) { client in
            let query = Operations.listHiringRoles.Input.Query(
                status: status?.rawValue, q: search.isEmpty ? nil : search,
                limit: limit.map(String.init), offset: offset > 0 ? String(offset) : nil
            )
            let data = try await client.listHiringRoles(query: query).ok.body.json.data
            return try HiringRoleList(roles: data.roles.map { try HiringRole($0) }, total: data.total)
        }
    }

    func hiringRole(_ scope: SessionScope, id: UUID) async -> Result<HiringRoleDetail, APIProblem> {
        await read(scope) { client in
            let data = try await client.getHiringRole(path: .init(id: id.uuidString.lowercased())).ok.body.json.data
            let role = try HiringRole(data.role)
            guard role.id == id else { throw APIProblem(.unreachable) }
            return HiringRoleDetail(role: role, applicationCount: data.applicationCount)
        }
    }

    /// `search` matches the person's name only. `archived` asks for the archived people instead, which
    /// the server answers only to someone who may see them.
    func hiringCandidates(
        _ scope: SessionScope, roleID: UUID? = nil, stage: HiringStage? = nil, search: String = "",
        archived: Bool = false, limit: Int? = nil, offset: Int = 0
    ) async -> Result<HiringCandidateList, APIProblem> {
        await read(scope) { client in
            let query = Operations.listHiringCandidates.Input.Query(
                roleId: roleID?.uuidString.lowercased(), stage: stage?.wireValue,
                q: search.isEmpty ? nil : search, archived: archived ? "true" : nil,
                limit: limit.map(String.init), offset: offset > 0 ? String(offset) : nil
            )
            let data = try await client.listHiringCandidates(query: query).ok.body.json.data
            return try HiringCandidateList(
                candidates: data.candidates.map { try HiringCandidate($0) }, total: data.total
            )
        }
    }

    func hiringCandidate(_ scope: SessionScope, id: UUID) async -> Result<HiringCandidateDetail, APIProblem> {
        await read(scope) { client in
            let data = try await client.getHiringCandidate(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            let candidate = try HiringCandidate(data.candidate)
            // Another person's record is never shown, whatever came back.
            guard candidate.id == id else { throw APIProblem(.unreachable) }
            return try HiringCandidateDetail(
                candidate: candidate, applications: data.applications.map { try HiringApplication($0) },
                rights: HiringCandidateRights(
                    canEdit: data.canEdit, canArchive: data.canArchive, canEditPay: data.canEditPay
                )
            )
        }
    }

    /// Earliest first, as the server sends them.
    func hiringInterviews(
        _ scope: SessionScope, status: HiringInterview.Status? = nil, applicationID: UUID? = nil,
        limit: Int? = nil, offset: Int = 0
    ) async -> Result<HiringInterviewList, APIProblem> {
        await read(scope) { client in
            let query = Operations.listHiringInterviews.Input.Query(
                status: status?.wireValue, applicationId: applicationID?.uuidString.lowercased(),
                limit: limit.map(String.init), offset: offset > 0 ? String(offset) : nil
            )
            let data = try await client.listHiringInterviews(query: query).ok.body.json.data
            return try HiringInterviewList(
                interviews: data.interviews.map { try HiringInterview($0) }, total: data.total
            )
        }
    }

    /// `status` is the server's word, such as `active` or `paused`.
    func hiringLinks(
        _ scope: SessionScope, roleID: UUID? = nil, status: String? = nil, limit: Int? = nil, offset: Int = 0
    ) async -> Result<HiringLinkList, APIProblem> {
        await read(scope) { client in
            let query = Operations.listHiringLinks.Input.Query(
                roleId: roleID?.uuidString.lowercased(), status: status,
                limit: limit.map(String.init), offset: offset > 0 ? String(offset) : nil
            )
            let data = try await client.listHiringLinks(query: query).ok.body.json.data
            let links = try data.links.map { try HiringLink($0) }
            guard links.allSatisfy({ (roleID == nil || $0.roleID == roleID) && (status == nil || $0.status == status) })
            else { throw APIProblem(.unreachable) }
            return HiringLinkList(links: links, total: data.total)
        }
    }
}
