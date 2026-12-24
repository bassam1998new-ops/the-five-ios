@testable import CoreNetwork
import Foundation
import Testing

/// Decode exact public generated response types; no transport, requests or permission assumptions.
struct HiringWorkToolsContractTests {
    @Test func currentWorkToolListSchemasDecode() throws {
        let tasks = try decode(Components.Schemas.TasksListResponse.self, "TasksListResponse")
        #expect(tasks.ok)
        #expect(tasks.data.tasks.first?.title == "Review sample checklist")
        let calendar = try decode(Components.Schemas.CalendarEventsListResponse.self, "CalendarEventsListResponse")
        #expect(calendar.data.events.first?.title == "Sample team planning")
        #expect(!calendar.data.canManage)
        let projects = try decode(Components.Schemas.ProjectsListResponse.self, "ProjectsListResponse")
        #expect(projects.data.projects.first?.name == "Office access update (sample)")
        #expect(!projects.data.canManage)
        let assets = try decode(Components.Schemas.AssetsListResponse.self, "AssetsListResponse")
        #expect(assets.data.assets.first?.code == "DEMO-001")
        #expect(!assets.data.canManage)
    }

    @Test func separateProjectDetailContainsMemberIDNotPersonDisplayName() throws {
        let project = try decode(Components.Schemas.ProjectDetailResponse.self, "ProjectDetailResponse")
        #expect(project.data.name == "Office access update (sample)")
        #expect(project.data.members.first?.role == "Coordinator")
    }

    @Test func hiringListAndDetailSchemasDecodeWithoutSensitiveValuesOrPipelineClaim() throws {
        let roles = try decode(Components.Schemas.HiringRolesListResponse.self, "HiringRolesListResponse")
        #expect(roles.data.roles.first?.title == "Sample product designer")
        let role = try decode(Components.Schemas.HiringRoleDetailResponse.self, "HiringRoleDetailResponse")
        #expect(role.data.role.title == "Sample product designer")
        #expect(role.data.applicationCount == 3)
        let candidates = try decode(
            Components.Schemas.HiringCandidatesListResponse.self, "HiringCandidatesListResponse"
        )
        #expect(candidates.data.candidates.first?.name == "Sample candidate A")
        let candidate = try decode(
            Components.Schemas.HiringCandidateDetailResponse.self, "HiringCandidateDetailResponse"
        )
        #expect(candidate.data.candidate.name == "Sample candidate A")
        #expect(candidate.data.candidate.email == nil)
        #expect(candidate.data.applications.isEmpty)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String) throws -> T {
        let url = try #require(Bundle.module.url(
            forResource: "hiring-worktools-contract-fixtures", withExtension: "json", subdirectory: "Fixtures"
        ))
        let bytes = try Data(contentsOf: url)
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let value = try #require(object[key])
        return try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: value))
    }
}
