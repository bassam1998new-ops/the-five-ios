import CoreAuth
@testable import CoreNetwork
import Foundation
import Testing

struct ManagementReadProjectionTests {
    private let user = "00000000-0000-4000-8000-000000000001"
    private let employee = "00000000-0000-4000-8000-000000000002"
    private let person = "00000000-0000-4000-8000-000000000003"
    private let record = "00000000-0000-4000-8000-000000000004"
    private let meta = #"{"requestId":"fixture-request","serverTime":"2026-12-24T10:00:00Z"}"#

    @Test func dashboardOnlyProjectsMatchedIdentityNotUnsafeAggregate() throws {
        let data = """
        {"todayAttendance":null,"weekSummary":{"daysPresent":0,"daysLate":0,"daysAbsent":0,"totalMinutes":0},
        "pendingApprovalsCount":901,"unreadNotificationsCount":0,"recentActivity":[],
        "viewer":{"userId":"\(user)","orgId":"fixture-org","orgName":"Sample workspace","role":null,
        "fullName":"Sample account","employeeId":null}}
        """
        let response = try decode(Components.Schemas.HomeResponse.self, data: data)
        let projected = ManagementReadProjection.dashboard(response, scope: scope())
        guard case let .success(identity) = projected else {
            Issue.record("Expected exact dashboard identity")
            return
        }
        #expect(identity.organizationName == "Sample workspace")
        #expect(identity.userID == user)
        #expect(!String(reflecting: identity).contains("Sample account"))
        #expect(ManagementReadProjection.dashboard(response, scope: scope(organization: "other-org")) == .unavailable)
    }

    @Test func approvalsRequireRequestedKindAndNeverClaimCompleteFromCounts() throws {
        let item = """
        {"id":"\(record)","kind":"leave","title":"Sample leave","subtitle":"Fixture note","requesterUserId":null,
        "status":"pending","createdAt":"2026-12-24T10:00:00.123Z"}
        """
        let counts = #""counts":{"total":1,"leave":1,"attendance":0,"payroll":0,"ai":0}"#
        let response = try decode(
            Components.Schemas.ApprovalsListResponse.self,
            data: "{\"items\":[\(item)],\(counts)}"
        )
        let result = ManagementReadProjection.approvals(response, kind: .leave)
        guard case let .success(window) = result else {
            Issue.record("Expected generated approval window")
            return
        }
        #expect(window.coverage == .receivedOnly)
        #expect(window.rows.count == 1)
        #expect(window.rows.first?.isPending == true)
        #expect(ManagementReadProjection.approvals(response, kind: .attendance) == .unavailable)
        let duplicate = try decode(
            Components.Schemas.ApprovalsListResponse.self, data: "{\"items\":[\(item),\(item)],\(counts)}"
        )
        #expect(ManagementReadProjection.approvals(duplicate, kind: .leave) == .unavailable)
    }

    @Test func directoryProjectsLimitedRowsAndPersonDetailRequiresBothIDs() throws {
        let row = """
        {"id":"\(employee)","personId":"\(person)","name":"Sample person","title":"Sample role","department":null,
        "branch":null,"status":"active","startDate":"2026-01-31"}
        """
        let directory = try decode(
            Components.Schemas.PeopleDirectoryResponse.self,
            data: "{\"items\":[\(row)],\"total\":90}"
        )
        guard case let .success(window) = ManagementReadProjection.people(directory) else {
            Issue.record("Expected generated directory row")
            return
        }
        #expect(window.coverage == .receivedOnly)
        let subject = try #require(window.rows.first?.id)
        let sampleAddress = ["fake", "example.invalid"].joined(separator: "@")
        let detail = """
        {"id":"\(employee)","personId":"\(person)","name":"Sample person","email":"\(sampleAddress)","phone":null,
        "title":null,"department":null,"branch":null,"code":null,"status":"active","startDate":"2026-01-31",
        "endDate":null,"managerId":null,"managerName":null,"canEdit":true}
        """
        let response = try decode(Components.Schemas.PersonDetailResponse.self, data: detail)
        guard case let .success(projected) = ManagementReadProjection.person(response, subject: subject) else {
            Issue.record("Expected exact employee/person pair")
            return
        }
        #expect(projected.person.id == subject)
        #expect(!String(reflecting: projected).contains(sampleAddress))
        let wrong = ManagementPersonSubject(employeeID: subject.employeeID, personID: UUID())
        #expect(ManagementReadProjection.person(response, subject: wrong) == .unavailable)
    }

    @Test func myTasksRejectsForeignOwnerEvenWhenResponseIsGenerated() throws {
        let task = """
        {"id":"\(record)","ownerId":"\(user)","title":"Sample task","notes":null,"priority":"normal","dueAt":null,
        "dueLocalDate":"2027-01-31","dueLocalTime":null,"dueTimeZone":null,"doneAt":null,"version":1,
        "createdAt":"2026-12-24T10:00:00Z"}
        """
        let response = try decode(Components.Schemas.TasksListResponse.self, data: "{\"tasks\":[\(task)]}")
        guard case let .success(window) = ManagementReadProjection.tasks(response, scope: scope()) else {
            Issue.record("Expected own task")
            return
        }
        #expect(window.coverage == .receivedOnly)
        #expect(window.rows.first?.ownerUserID == user)
        let foreign = try decode(
            Components.Schemas.TasksListResponse.self,
            data: "{\"tasks\":[\(task.replacingOccurrences(of: user, with: person))]}"
        )
        #expect(ManagementReadProjection.tasks(foreign, scope: scope()) == .unavailable)
    }

    private func scope(organization: String = "fixture-org") -> SessionScope {
        SessionScope(
            userID: user, sessionID: "fixture-session", organizationID: organization,
            personID: person, generation: UUID()
        )
    }

    private func decode<Value: Decodable>(_ type: Value.Type, data: String) throws -> Value {
        try JSONDecoder().decode(type, from: Data("{\"ok\":true,\"data\":\(data),\"meta\":\(meta)}".utf8))
    }
}
