import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// A synthetic response, never a staging or production API.
private struct OverviewWire: ClientTransport {
    let json: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}

@Suite("Management Home typed overview")
struct ManagementHomeOverviewAPITests {
    private let day = "2026-12-28"
    private let tiles = """
    {"id":"people","destination":"people","reading":{"state":"loaded","count":0}},
    {"id":"roles","destination":"roles","reading":{"state":"partial","loadedCount":7}},
    {"id":"interviews","destination":null,"reading":{"state":"unavailable"}}
    """

    @Test func aReadDistinguishesZeroPartialUnavailableAndNotAdmitted() async throws {
        let user = try await SignedIn(.owner)
        let reading = try await read(user, tiles: tiles).get()
        let overview = try #require(reading.overview)
        #expect(overview.authorityRevision == 1 && overview.evaluatedForCairoDate == day)
        #expect(overview.tiles.map(\.reading) == [.loaded(0), .partial(7), .unavailable])
        #expect(overview.tiles.last?.destination == nil)
        #expect(overview.leave == .notAdmitted && overview.attendanceCorrection == .loaded(2))
    }

    @Test func anOlderServerDoesNotInventAnOverview() async throws {
        let user = try await SignedIn(.owner)
        let result = try await read(user, tiles: nil).get()
        #expect(result.overview == nil && result.pendingApprovals == nil)
        #expect(result.daysPresent == nil && result.daysLate == nil && !result.weekNotCounted)
        #expect(result.unreadNotifications == 2)
    }

    @Test(arguments: [
        "wrong-viewer", "wrong-link", "wrong-revision", "wrong-day", "duplicate", "wrong-destination", "negative",
    ])
    func malformedOrChangedReadIsNeverPublished(_ scenario: String) async throws {
        let user = try await SignedIn(.owner)
        let sentTiles: String = switch scenario {
        case "duplicate":
            tiles + #",{"id":"people","destination":"people","reading":{"state":"loaded","count":1}}"#
        case "wrong-destination":
            tiles.replacingOccurrences(of: #""destination":"people""#, with: #""destination":"roles""#)
        case "negative":
            tiles.replacingOccurrences(of: #""count":0"#, with: #""count":-1"#)
        default: tiles
        }
        let result = try await read(
            user, tiles: sentTiles, revision: scenario == "wrong-revision" ? 2 : 1,
            evaluated: scenario == "wrong-day" ? "2026-12-29" : day, wrongViewer: scenario == "wrong-viewer",
            wrongLink: scenario == "wrong-link"
        )
        #expect(result.failure?.kind == .unreachable)
    }

    @Test func previewUsesItsExistingVisibleRecordsForOwnerAndLead() async throws {
        let server = PreviewServer(enabling: ["home"])
        let owner = try await SignedIn(.owner, server: server)
        let lead = try await SignedIn(.lead, server: server)
        let ownerRead = try await current(owner)
        let leadRead = try await current(lead)
        let ownerOverview = try #require(ownerRead.overview)
        let leadOverview = try #require(leadRead.overview)
        #expect(ownerOverview.tiles.map(\.id) == [.people, .roles, .interviews])
        #expect(ownerOverview.tiles.first?.reading == .loaded(7))
        #expect(leadOverview.tiles.map(\.id) == [.people])
        #expect(leadOverview.tiles.first?.reading == .loaded(1))
        #expect(leadOverview.attendanceCorrection == .notAdmitted)
        let employee = try await SignedIn(.employee, server: server)
        let own = try await current(employee)
        #expect(own.overview == nil && own.pendingApprovals == nil)
    }

    @Test func anUnlinkedCurrentViewerMustNotReceiveALinkedProjection() async throws {
        let office = try await SignedIn(.office)
        let matching = try await read(office, tiles: tiles).get()
        #expect(matching.overview != nil)
        let mismatched = try await read(office, tiles: tiles, wrongLink: true)
        #expect(mismatched.failure?.kind == .unreachable)
    }

    private func current(_ user: SignedIn) async throws -> ManagementDashboard {
        let authority = try #require(await user.session.authority(for: user.scope))
        return try await user.api.managementDashboard(
            user.scope, employeeID: authority.employeeID, authorityRevision: authority.revision,
            on: WorkplaceTime.day(of: Date())
        ).get()
    }

    private func read(
        _ user: SignedIn, tiles: String?, revision: Int = 1,
        evaluated: String? = nil, wrongViewer: Bool = false, wrongLink: Bool = false
    ) async throws -> Result<ManagementDashboard, APIProblem> {
        let part = tiles.map { rows in
            """
            ,"managementOverview":{"authorityRevision":\(revision),"evaluatedForCairoDate":"\(evaluated ?? day)",
            "tiles":[\(rows)],"mobileApprovals":{"leave":{"state":"not_admitted"},
            "attendanceCorrection":{"state":"loaded","count":2}}}
            """
        } ?? ""
        let viewer = wrongViewer ? "different" : user.scope.userID
        let authority = try #require(await user.session.authority(for: user.scope))
        let linked: UUID? = wrongLink ? (authority.employeeID == nil ? UUID() : nil) : authority.employeeID
        let employee = linked.map { "\"\($0.uuidString.lowercased())\"" } ?? "null"
        let body = """
        {"ok":true,"meta":{"requestId":"sample","serverTime":"2026-12-28T10:00:00Z"},"data":{
        "todayAttendance":null,"pendingApprovalsCount":0,"unreadNotificationsCount":2,"recentActivity":[],
        "weekSummary":{"daysPresent":0,"daysLate":0},
        "viewer":{"userId":"\(viewer)","orgId":"\(user.scope.organizationID)","orgName":"Sample Company",
        "role":null,"fullName":"Sample Person","employeeId":\(employee)}\(part)}}
        """
        let candidate = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: OverviewWire(json: body)
        )
        let connection = try #require(candidate)
        return await connection.api(authorization: user.session)
            .managementDashboard(user.scope, employeeID: authority.employeeID, authorityRevision: 1, on: day)
    }
}
