import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@MainActor
private final class BusinessWireLease {
    var active = true
}

private struct BusinessRetiringWire: ClientTransport {
    let server: PreviewServer
    let lease: BusinessWireLease

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let result = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        await MainActor.run { lease.active = false }
        return result
    }
}

private struct BusinessFixedWire: ClientTransport {
    let json: String

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        (.init(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}

@MainActor
@Suite("Business generated scope and receipt boundaries")
struct BusinessAdmissionWireTests {
    @Test func retiredBusinessAndPayrollWrappersDispatchNothing() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["company", "support", "payroll"]))
        let lease = BusinessWireLease()
        let business = me.api.businessPageAccess(me.scope) { lease.active }
        let payroll = me.api.payrollPageAccess(me.scope) { lease.active }
        lease.active = false
        let before = await me.server.requests
        #expect(await business.companySettings().failure?.kind == .signedOut)
        #expect(await business.supportTickets(offset: 0).failure?.kind == .signedOut)
        #expect(await payroll.hub().failure?.kind == .signedOut)
        let change = CompanyChange(values: [.industry: "Synthetic"], stamp: "2030-01-01T00:00:00Z")
        #expect(await business.updateCompanySettings(key: UUID(), change).failure?.kind == .signedOut)
        #expect(await me.server.requests == before)
        #expect(await me.session.owns(me.scope))
    }

    @Test func aSuccessfulOriginalResponseCannotSurviveLocalRetirement() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["company"]))
        let lease = BusinessWireLease()
        let wire = BusinessRetiringWire(server: me.server, lease: lease)
        let api = LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
            transport: wire
        )
        let access = api.businessPageAccess(me.scope) { lease.active }
        let before = await me.server.requests.count
        #expect(await access.companySettings().failure?.kind == .signedOut)
        #expect(!lease.active)
        #expect(await Array(me.server.requests.dropFirst(before)) == ["GET /v1/company/settings"])
        #expect(await me.session.owns(me.scope))
    }

    private func fixed(_ me: SignedIn, data: String) -> LiveAPI {
        let json = #"{"ok":true,"data":\#(data),"meta":{"requestId":"qa","serverTime":"2026-12-27T00:00:00Z"}}"#
        return LiveAPI(
            serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
            transport: BusinessFixedWire(json: json)
        )
    }

    private func ticket(id: UUID, reporter: String) -> String {
        """
        {"id":"\(id)","reporterId":"\(reporter)","assigneeId":null,"subject":"Synthetic case",
        "body":"Synthetic case body","kind":"bug","severity":"normal","status":"open",
        "attachmentStoragePath":null,"category":null,"createdAt":"2026-12-27T00:00:00Z",
        "updatedAt":"2026-12-27T00:00:00Z"}
        """
    }

    @Test func foreignSupportThreadAndWrongTicketAreNeverProjected() async throws {
        let me = try await SignedIn(.owner)
        let id = UUID()
        let own = ticket(id: id, reporter: me.scope.userID)
        let answer = try await fixed(me, data: #"{"ticket":\#(own),"messages":[]}"#)
            .supportThread(me.scope, id: id).get()
        #expect(answer.ticket.id == id)
        for bad in [ticket(id: UUID(), reporter: me.scope.userID), ticket(id: id, reporter: UUID().uuidString)] {
            let response = await fixed(me, data: #"{"ticket":\#(bad),"messages":[]}"#)
                .supportThread(me.scope, id: id)
            #expect(response.failure?.kind == .unreachable)
        }
        let foreignRow = ticket(id: id, reporter: UUID().uuidString)
        let limited = await fixed(me, data: #"{"tickets":[\#(foreignRow)],"canViewAll":false}"#)
            .supportTickets(me.scope, offset: 0)
        #expect(limited.failure?.kind == .unreachable)
    }
}
