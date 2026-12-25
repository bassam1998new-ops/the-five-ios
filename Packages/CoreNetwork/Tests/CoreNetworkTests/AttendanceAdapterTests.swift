import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// The preview server with one piece of its answers altered, as a broken server would send them.
private struct Altered: ClientTransport {
    let server: PreviewServer
    let find: String
    let replacement: String

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard let content else { return (response, nil) }
        let text = try await String(collecting: content, upTo: 1024 * 1024)
        return (response, HTTPBody(text.replacingOccurrences(of: find, with: replacement)))
    }
}

@Suite("Attendance and document answers")
struct AttendanceAdapterTests {
    private func altered(_ signedIn: SignedIn, _ find: String, _ replacement: String) -> LiveAPI {
        LiveAPI(
            serverURL: signedIn.api.serverURL, network: signedIn.api.network,
            authorization: signedIn.api.authorization,
            transport: Altered(server: signedIn.server, find: find, replacement: replacement)
        )
    }

    @Test(arguments: [("\"createdAt\":\"", "\"createdAt\":\"soon "), ("\"date\":\"", "\"date\":\"0")])
    func aMalformedCorrectionFailsInsteadOfBeingGuessed(find: String, replacement: String) async throws {
        let employee = try await SignedIn(.employee)
        let result = await altered(employee, find, replacement).myCorrections(employee.scope)
        #expect(result == .failure(APIProblem(.unreachable)))
    }

    @Test func anUnknownStateOrTypeStaysNeutral() async throws {
        let server = PreviewServer(enabling: ["attendance_team", "documents"])
        let owner = try await SignedIn(.owner, server: server)
        let team = try await altered(owner, "on_leave", "on_mission")
            .teamDay(owner.scope, day: WorkplaceTime.day(of: Date())).get()
        #expect(team.people.last?.state == .unknown)
        let documents = try await altered(owner, "\"passport\"", "\"badge\"")
            .documents(owner.scope, employeeID: nil).get()
        #expect(documents.contains { $0.kind == .unknown("badge") })
    }

    @Test func aListForOnePersonRefusesSomeoneElsesRecord() async throws {
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: ["documents"]))
        let own = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000201"))
        let result = await altered(
            employee, "\"employeeId\":\"00000000-0000-4000-8000-000000000201\"",
            "\"employeeId\":\"00000000-0000-4000-8000-000000000202\""
        ).documents(employee.scope, employeeID: own)
        #expect(result == .failure(APIProblem(.unreachable)))
    }

    @Test func aFileLinkMustBeEncrypted() async throws {
        let employee = try await SignedIn(.employee)
        let link = try DocumentLink(url: #require(URL(string: "http://storage.example.invalid/a")), filename: "a.pdf")
        #expect(await employee.api.documentData(employee.scope, link) == .failure(APIProblem(.unreachable)))
        #expect(await employee.server.requests.allSatisfy { !$0.hasSuffix("/a") })
    }

    @Test func aTotalThatWasNeverAddedUpIsNotShown() {
        let day = PersonMonthDay(
            day: "2026-03-01", state: .present, firstIn: "09:00", lastOut: "17:00", minutes: nil, lateMinutes: nil
        )
        #expect(AttendanceWire.workedMinutes("0h 0m", days: [day]) == nil)
        #expect(AttendanceWire.workedMinutes("0h 0m", days: []) == 0)
        #expect(AttendanceWire.workedMinutes("12h 5m", days: []) == 725)
    }
}
