import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private actor ManualEligibilityWireFixture: ClientTransport {
    struct Call: Sendable, Equatable {
        let operation: String
        let isGET: Bool
        let path: String?
        let workplace: String?
        let hasAuthorization: Bool
        let hasBody: Bool
        let hasWriteKey: Bool
    }

    private(set) var calls: [Call] = []
    let status: HTTPResponse.Status
    let payload: String

    init(status: HTTPResponse.Status = .ok, payload: String) {
        self.status = status
        self.payload = payload
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL _: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let workplace = HTTPField.Name("X-Workplace-Id").flatMap { request.headerFields[$0] }
        let key = HTTPField.Name("Idempotency-Key").flatMap { request.headerFields[$0] }
        calls.append(Call(operation: operationID, isGET: request.method == .get, path: request.path,
                          workplace: workplace, hasAuthorization: request.headerFields[.authorization] != nil,
                          hasBody: body != nil, hasWriteKey: key != nil))
        return (.init(status: status, headerFields: [.contentType: "application/json"]), HTTPBody(Data(payload.utf8)))
    }
}

@Suite("Selected manual attendance review adapter")
struct ManualAttendanceEligibilityAPITests {
    private let date = "2026-12-26"
    private let evaluated = "2026-12-27"

    private func api(_ signedIn: SignedIn, fixture: ManualEligibilityWireFixture) -> LiveAPI {
        LiveAPI(serverURL: signedIn.api.serverURL, network: signedIn.api.network,
                authorization: signedIn.session, transport: fixture)
    }

    private func envelope(_ data: String) -> String {
        """
        {"ok":true,"data":\(data),"meta":{"requestId":"synthetic","serverTime":"2026-12-27T00:00:00Z"}}
        """
    }

    private func answer(employee: UUID, date: String, evaluated: String, eligible: Bool) -> String {
        """
        {"employeeId":"\(employee.uuidString.lowercased())","date":"\(date)",
          "evaluatedForCairoDate":"\(evaluated)","reviewEligible":\(eligible)}
        """
    }

    @Test func selectedTeamDayKeepsOnlyItsExactPersonAndDate() async throws {
        let signedIn = try await SignedIn(.owner)
        let employee = UUID()
        let other = UUID()
        func row(_ id: UUID) -> String {
            """
            {"employeeId":"\(id.uuidString.lowercased())","name":"Synthetic person","state":"present",
             "firstIn":"09:00","lastOut":null,"lateMin":null}
            """
        }
        let selected = row(employee)
        let foreign = row(other)
        let payload = """
        {"date":"\(date)","evaluatedForCairoDate":"\(evaluated)","people":[\(foreign),\(selected)],"person":\(selected)}
        """
        let fixture = ManualEligibilityWireFixture(payload: envelope(payload))
        let result = try await api(signedIn, fixture: fixture).selectedTeamDay(
            signedIn.scope, person: employee, date: date
        ).get()
        #expect(result.person.id == employee && result.day == date && result.evaluatedForCairoDate == evaluated)
        let calls = await fixture.calls
        #expect(calls.count == 1 && calls.first?.isGET == true && calls.first?.hasWriteKey == false)
        for wrong in [foreign, "null"] {
            let answer = """
            {"date":"\(date)","evaluatedForCairoDate":"\(evaluated)","people":[\(foreign)],"person":\(wrong)}
            """
            let wrongFixture = ManualEligibilityWireFixture(payload: envelope(answer))
            let wrongResult = await api(signedIn, fixture: wrongFixture).selectedTeamDay(
                signedIn.scope, person: employee, date: date
            )
            #expect(wrongResult == .failure(APIProblem(wrong == "null" ? .notFound : .unreachable)))
        }
    }

    @Test func theExactSelectedReadUsesTheCurrentSessionWithoutGuessingAWorkspaceOrSendingAWrite() async throws {
        let signedIn = try await SignedIn(.owner)
        let employee = UUID()
        for eligible in [true, false] {
            let fixture = ManualEligibilityWireFixture(
                payload: envelope(answer(employee: employee, date: date, evaluated: evaluated, eligible: eligible))
            )
            let result = try await api(signedIn, fixture: fixture).manualAttendanceEligibility(
                signedIn.scope, employee: employee, date: date
            ).get()
            #expect(result.employeeID == employee && result.date == date)
            #expect(result.evaluatedForCairoDate == evaluated && result.reviewEligible == eligible)
            let calls = await fixture.calls
            let call = try #require(calls.first)
            #expect(calls.count == 1 && call.isGET && !call.hasBody && !call.hasWriteKey)
            #expect(call.operation == "getAttendanceTeamPeopleIdManualentryeligibility")
            let path = "/v1/attendance/team/people/\(employee.uuidString.lowercased())"
            #expect(call.path == path + "/manual-entry-eligibility?date=\(date)")
            #expect(call.hasAuthorization && call.workplace == nil)
        }
    }

    @Test func absentOrWrongWireFactsDoNotBecomeIneligible() async throws {
        let signedIn = try await SignedIn(.owner)
        let employee = UUID()
        let id = employee.uuidString.lowercased()
        let malformed = [
            answer(employee: UUID(), date: date, evaluated: evaluated, eligible: true),
            answer(employee: employee, date: "2026-12-25", evaluated: evaluated, eligible: false),
            answer(employee: employee, date: date, evaluated: "2026-12-26", eligible: true),
            answer(employee: employee, date: date, evaluated: "2027-13-15", eligible: true),
            answer(employee: employee, date: date, evaluated: "2028-01-01", eligible: true),
            #"{"employeeId":"\#(id)","date":"\#(date)","evaluatedForCairoDate":"\#(evaluated)"}"#,
            #"{"employeeId":"\#(id)","date":"\#(date)","evaluatedForCairoDate":"\#(evaluated)","reviewEligible":null}"#,
        ]
        let refusedEnvelope = envelope(answer(employee: employee, date: date, evaluated: evaluated, eligible: true))
            .replacingOccurrences(of: "\"ok\":true", with: "\"ok\":false")
        for payload in malformed.map(envelope) + [refusedEnvelope] {
            let fixture = ManualEligibilityWireFixture(payload: payload)
            let result = await api(signedIn, fixture: fixture).manualAttendanceEligibility(
                signedIn.scope, employee: employee, date: date
            )
            #expect(result == .failure(.init(.unreachable)))
        }
    }

    @Test func aRefusalOrUnavailableEndpointStaysAnErrorNotAReviewedFalseFact() async throws {
        let signedIn = try await SignedIn(.owner)
        for (status, kind) in [
            (HTTPResponse.Status.forbidden, APIProblem.Kind.denied), (.notFound, .notFound),
            (.serviceUnavailable, .unreachable), (.notImplemented, .notAvailable),
        ] {
            let fixture = ManualEligibilityWireFixture(status: status, payload: "{}")
            let result = await api(signedIn, fixture: fixture).manualAttendanceEligibility(
                signedIn.scope, employee: UUID(), date: date
            )
            #expect(result == .failure(.init(kind)))
        }
    }

    @Test func invalidDayAndEndedScopeNeverReachTheTransport() async throws {
        let signedIn = try await SignedIn(.owner)
        let fixture = ManualEligibilityWireFixture(payload: "{}")
        let client = api(signedIn, fixture: fixture)
        #expect(await client.manualAttendanceEligibility(signedIn.scope, employee: UUID(), date: "2026-02-29")
            == .failure(.init(.invalid)))
        _ = await signedIn.session.signOut()
        #expect(await client.manualAttendanceEligibility(signedIn.scope, employee: UUID(), date: date)
            == .failure(.init(.signedOut)))
        #expect(await fixture.calls.isEmpty)
    }

    @Test func theReviewWindowUsesExactPastCairoDaysOnly() {
        #expect(ManualAttendanceEligibility.isReviewDate("2025-12-26", evaluatedOn: evaluated))
        #expect(ManualAttendanceEligibility.isReviewDate(date, evaluatedOn: evaluated))
        for invalid in ["2025-12-25", evaluated, "2026-12-28", "2026-02-29", "2026-12-26T00:00Z"] {
            #expect(!ManualAttendanceEligibility.isReviewDate(invalid, evaluatedOn: evaluated))
        }
    }
}
