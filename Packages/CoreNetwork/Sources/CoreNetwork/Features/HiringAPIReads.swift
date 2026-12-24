import CoreAuth
import Foundation

public extension LiveAPI {
    func hiringRoles(_ scope: SessionScope) async -> Result<HiringRoleList, APIProblem> {
        await read(scope) { client in
            let data = try await client.listHiringRoles().ok.body.json.data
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

    func hiringCandidates(_ scope: SessionScope) async -> Result<HiringCandidateList, APIProblem> {
        await read(scope) { client in
            let data = try await client.listHiringCandidates().ok.body.json.data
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
                candidate: candidate, applications: data.applications.map { try HiringApplication($0) }
            )
        }
    }

    func hiringInterviews(_ scope: SessionScope) async -> Result<HiringInterviewList, APIProblem> {
        await read(scope) { client in
            let data = try await client.listHiringInterviews().ok.body.json.data
            return try HiringInterviewList(
                interviews: data.interviews.map { try HiringInterview($0) }, total: data.total
            )
        }
    }

    func hiringLinks(_ scope: SessionScope) async -> Result<HiringLinkList, APIProblem> {
        await read(scope) { client in
            let data = try await client.listHiringLinks().ok.body.json.data
            return try HiringLinkList(links: data.links.map { try HiringLink($0) }, total: data.total)
        }
    }
}
