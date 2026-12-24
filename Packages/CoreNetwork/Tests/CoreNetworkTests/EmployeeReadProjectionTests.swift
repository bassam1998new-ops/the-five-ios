import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

struct EmployeeReadProjectionTests {
    @Test func profileIdentityChecksUserOrganizationAndPerson() throws {
        let payload = try JSONDecoder().decode(
            Components.Schemas.ProfileResponse.self, from: Data(profileFixture.utf8)
        )
        let result = EmployeeReadProjection.identity(payload, scope: scope)
        guard case let .success(identity) = result else {
            Issue.record("Expected positively matching own identity")
            return
        }
        #expect(identity.displayName == "Fixture employee")
        #expect(identity.roleLabel == "Fixture label")
        let foreign = SessionScope(
            userID: scope.userID, sessionID: scope.sessionID, organizationID: "foreign",
            personID: scope.personID, generation: UUID()
        )
        #expect(EmployeeReadProjection.identity(payload, scope: foreign) == .unavailable)
    }

    @Test func ownLeaveGeneratedInputCannotSelectTeam() {
        let input = EmployeeReadAPI.leaveInput(.approved)
        #expect(input.query.scope == .me)
        #expect(input.query.status == .approved)
    }

    @Test func legacyLeaveZeroIsNotVerifiedAndForeignSubjectRejectsWholeWindow() throws {
        let payload = try JSONDecoder().decode(
            Components.Schemas.LeaveRequestsResponse.self, from: Data(leaveFixture.utf8)
        )
        let result = EmployeeReadProjection.leave(payload, employeeID: employeeID)
        guard case let .success(window) = result else {
            Issue.record("Expected own received window")
            return
        }
        #expect(window.coverage == .limited)
        #expect(window.requests.count == 1)
        #expect(window.requests.first?.workdays == .unavailable)
        #expect(
            EmployeeReadProjection.leave(payload, employeeID: "00000000-0000-4000-8000-000000000002")
                == .unavailable
        )
    }

    @Test func androidConfigurationAndUnprovenCurrentContractFailClosed() throws {
        let ios = try JSONDecoder().decode(
            Components.Schemas.MobileConfigResponse.self, from: Data(configFixture.utf8)
        )
        #expect(MobileLaunchGate.currentContract == .unavailable)
        #expect(MobileConfigProjection.gate(response: ios, installedBuild: 3, arabic: false) == .supported)
        let android = try JSONDecoder().decode(
            Components.Schemas.MobileConfigResponse.self,
            from: Data(configFixture.replacingOccurrences(of: "\"ios\"", with: "\"android\"").utf8)
        )
        #expect(MobileConfigProjection.gate(response: android, installedBuild: 3, arabic: false) == .unavailable)
        let url = try #require(URL(string: "https://example.invalid/update"))
        #expect(
            MobileConfigProjection.gate(response: ios, installedBuild: 1, arabic: false)
                == .updateRequired(url: url, latestName: "3")
        )
        #expect(
            MobileConfigProjection.gate(response: ios, installedBuild: 2, arabic: false)
                == .updateRecommended(url: url, latestName: "3")
        )
    }

    @Test func heldLiveLeaveDoesNotSendAndCandidateUsesGeneratedOwnScope() async throws {
        let currentScope = scope
        let transport = EmployeeReadFixtureTransport(json: leaveFixture)
        let api = try EmployeeReadAPI(
            serverURL: #require(URL(string: "https://example.invalid")),
            network: NetworkClient(observability: Observability()),
            authorization: EmployeeReadFixtureAuthorization(scope: currentScope),
            transport: transport
        )
        #expect(await api.ownLeave(scope: currentScope, employeeID: employeeID, status: .approved) == .unavailable)
        #expect(await transport.requestCount() == 0)
        let result = await api.ownLeaveCandidate(scope: currentScope, employeeID: employeeID, status: .approved)
        guard case let .success(window) = result else {
            Issue.record("Expected generated fixture response")
            return
        }
        #expect(window.requests.count == 1)
        #expect(await transport.requestCount() == 1)
        #expect(await transport.requestedOwnApproved())
    }

    private var scope: SessionScope {
        SessionScope(
            userID: "fixture-user", sessionID: "fixture-session", organizationID: "fixture-org",
            personID: "fixture-person", generation: UUID()
        )
    }

    private let employeeID = "00000000-0000-4000-8000-000000000001"

    private let profileFixture = #"""
    {"ok":true,"data":{"userId":"fixture-user","personId":"fixture-person","orgId":"fixture-org",
    "fullName":"Fixture employee","email":null,"phone":null,"emergencyContact":null,"locale":"en",
    "avatarUrl":null,"role":"Fixture label","jobTitle":null},
    "meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#

    private let leaveFixture = #"""
    {"ok":true,"data":{"items":[{
    "id":"00000000-0000-4000-8000-000000000003","employeeId":"00000000-0000-4000-8000-000000000001",
    "employeeName":null,"leaveTypeId":"00000000-0000-4000-8000-000000000004","leaveTypeName":"Fixture leave",
    "startDate":"2027-01-01","endDate":"2027-01-02","workdays":0,"status":"approved",
    "reason":null,"decisionNote":null,"decidedAt":null,"createdAt":"2026-12-23T00:00:00Z"}]},
    "meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#

    private let configFixture = #"""
    {"ok":true,"data":{"platform":"ios","minSupportedCode":2,"recommendedCode":3,"latestCode":3,
    "latestName":"3","updateUrl":"https://example.invalid/update","maintenanceEnabled":false,
    "maintenanceTitleEn":null,"maintenanceTitleAr":null,"maintenanceBodyEn":null,"maintenanceBodyAr":null,
    "featureFlags":{}},"meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#
}

private actor EmployeeReadFixtureAuthorization: SessionAuthorizationProviding {
    let scope: SessionScope
    private let revision = UUID()
    private var retired = false

    init(scope: SessionScope) {
        self.scope = scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        guard scope == self.scope, !retired else { throw SessionError.staleSession }
        return SessionCredential(scope: scope, accessToken: "synthetic", revision: revision)
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError.unavailable
    }

    func isCurrent(_ scope: SessionScope) async -> Bool {
        scope == self.scope && !retired
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        if rejected.scope == scope, rejected.revision == revision {
            retired = true
        }
    }
}

private actor EmployeeReadFixtureTransport: ClientTransport {
    let json: String
    private var operationIDs: [String] = []
    private var queryItems: [URLQueryItem] = []

    init(json: String) {
        self.json = json
    }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        operationIDs.append(operationID)
        if let path = request.path {
            queryItems = URLComponents(string: "https://example.invalid" + path)?.queryItems ?? []
        }
        let response = HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"])
        return (response, HTTPBody(json))
    }

    func requestCount() -> Int {
        operationIDs.count
    }

    func requestedOwnApproved() -> Bool {
        operationIDs == ["listLeaveRequests"]
            && queryItems.contains(URLQueryItem(name: "scope", value: "me"))
            && queryItems.contains(URLQueryItem(name: "status", value: "approved"))
    }
}
