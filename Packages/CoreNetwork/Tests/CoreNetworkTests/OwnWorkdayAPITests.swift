import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private actor OwnWorkdayWire: ClientTransport {
    struct Call: Equatable, Sendable {
        let operation: String
        let method: HTTPRequest.Method
        let path: String?
        let workplace: String?
        let hasBody: Bool
        let hasKey: Bool
        let hasAuthorization: Bool
    }

    private(set) var calls: [Call] = []
    let payload: String
    let status: HTTPResponse.Status

    init(_ payload: String, status: HTTPResponse.Status = .ok) {
        self.payload = payload
        self.status = status
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL _: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let workplace = HTTPField.Name("X-Workplace-Id").flatMap { request.headerFields[$0] }
        let key = HTTPField.Name("Idempotency-Key").flatMap { request.headerFields[$0] }
        calls.append(Call(
            operation: operationID, method: request.method, path: request.path, workplace: workplace,
            hasBody: body != nil, hasKey: key != nil, hasAuthorization: request.headerFields[.authorization] != nil
        ))
        return (.init(status: status, headerFields: [.contentType: "application/json"]), HTTPBody(Data(payload.utf8)))
    }
}

@Suite("Own current workday adapter")
struct OwnWorkdayAPITests {
    private let day = "2026-12-28"

    private func api(_ me: SignedIn, _ wire: OwnWorkdayWire) -> LiveAPI {
        LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network,
            authorization: me.session, transport: wire
        )
    }

    private func answer(
        day: String = "2026-12-28", state: String = "working", source: String = "person_shift",
        hours: String = #"{"start":"09:00","end":null,"dailyHours":7.5}"#, ok: Bool = true
    ) -> String {
        """
        {"ok":\(ok),"data":{"date":"\(day)","schedule":{"state":"\(state)","source":"\(source)",
          "hours":\(hours),"name":"Sample shift"}},"meta":{"requestId":"sample","serverTime":"2026-12-28T00:00:00Z"}}
        """
    }

    @Test func aScheduleIsOneScopedGETWithoutDateOrEmployeeSelectorsOrWriteKey() async throws {
        let me = try await SignedIn(.employee)
        let wire = OwnWorkdayWire(answer())
        let value = try await api(me, wire).ownWorkday(me.scope, expectedDay: day).get()
        #expect(value.day == day && value.state == .working && value.source == .personShift)
        #expect(value.hours?.start == "09:00" && value.hours?.end == nil && value.hours?.dailyHours == 7.5)
        #expect(value.name == "Sample shift")
        let calls = await wire.calls
        let expected = OwnWorkdayWire.Call(
            operation: "getAttendanceMeWorkday", method: .get, path: "/v1/attendance/me/workday",
            workplace: me.scope.organizationID, hasBody: false, hasKey: false, hasAuthorization: true
        )
        #expect(calls == [expected])
    }

    @Test(arguments: [OwnWorkday.State.working, .off, .unknown, .notApplicable])
    func missingHoursDoNotChangeTheServerState(state: OwnWorkday.State) async throws {
        let me = try await SignedIn(.employee)
        let wire = OwnWorkdayWire(answer(state: state.rawValue, source: "none", hours: "null"))
        let value = try await api(me, wire).ownWorkday(me.scope, expectedDay: day).get()
        #expect(value.state == state && value.hours == nil && value.source == .none)
    }

    @Test func falseSuccessWrongDayAndBrokenHoursAreNotPublished() async throws {
        let me = try await SignedIn(.employee)
        let invalid = [
            answer(ok: false),
            answer(day: "2026-12-27"),
            answer(state: "maybe"),
            answer(source: "somewhere"),
            answer(hours: #"{"start":"25:01","end":null,"dailyHours":8}"#),
            answer(hours: #"{"start":"09:00","end":"17:60","dailyHours":8}"#),
            answer(hours: #"{"start":"09:00","end":null,"dailyHours":0}"#),
            answer(hours: #"{"start":"09:00","end":null,"dailyHours":25}"#),
        ]
        for payload in invalid {
            let wire = OwnWorkdayWire(payload)
            let result = await api(me, wire).ownWorkday(me.scope, expectedDay: day)
            #expect(result == .failure(APIProblem(.unreachable)))
        }
    }

    @Test func aRefusedOrUnavailableScheduleIsNotADayOff() async throws {
        let me = try await SignedIn(.employee)
        for status in [HTTPResponse.Status.forbidden, .serviceUnavailable] {
            let code = status == .forbidden ? "workspace_denied" : "service_unavailable"
            let kind: APIProblem.Kind = status == .forbidden ? .denied : .unreachable
            let payload = """
            {"ok":false,"error":{"code":"\(code)","message":"Sample refusal","requestId":"sample"}}
            """
            let wire = OwnWorkdayWire(payload, status: status)
            let result = await api(me, wire).ownWorkday(me.scope, expectedDay: day)
            guard case let .failure(problem) = result else {
                Issue.record("A refused schedule cannot become a successful workday.")
                continue
            }
            #expect(problem.kind == kind)
        }
    }
}
