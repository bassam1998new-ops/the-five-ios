import CoreAuth
import CoreContracts
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@MainActor
private final class CheckinWireAdmission {
    private(set) var allowed = true
    func retire() {
        allowed = false
    }
}

private struct RetiringCheckinWire: ClientTransport {
    let server: PreviewServer
    let admission: CheckinWireAdmission

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let response = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        await admission.retire()
        return response
    }
}

@MainActor
@Suite("Check-in local wire admission")
struct CheckinScopedAccessTests {
    @Test(arguments: [false, true])
    func a401AfterFeatureRetirementNeverRefreshesOrReplays(write: Bool) async throws {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: ["checkin"]))
        let admission = CheckinWireAdmission()
        let transport = RetiringCheckinWire(server: me.server, admission: admission)
        let candidate = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: transport
        )
        let connection = try #require(candidate)
        let access = connection.api(authorization: me.session).checkinAccess(me.scope) { admission.allowed }
        let id = UUID().uuidString.lowercased()
        let path = write ? "POST /v1/checkin/attempts" : "GET /v1/checkin/attempts/\(id)"
        let before = await me.server.requests.count
        await me.server.failNext("/v1/checkin/attempts", .refused(status: 401, code: "unauthenticated"))
        let result: CheckinRefusal?
        if write {
            let draft = CheckinDraft(kind: .checkIn, reportedAt: Date(), proof: .officeCode(redemption: UUID()))
            switch await access.start(key: UUID(), draft) {
            case .success: result = nil
            case let .failure(problem): result = problem
            }
        } else {
            switch await access.status(id) {
            case .success: result = nil
            case let .failure(problem): result = problem
            }
        }
        #expect(result?.problem.kind == .signedOut && !admission.allowed)
        #expect(await Array(me.server.requests.dropFirst(before)) == [path])
        #expect(await me.server.writeKeys.count == (write ? 1 : 0))
    }
}
