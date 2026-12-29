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

    @Test func companyReadCannotTurnBrokenStoredFactsIntoAnEditableCompany() async throws {
        let me = try await SignedIn(.owner)
        let valid = """
        {"id":"\(me.scope.organizationID)","name":"Sample Company","legalName":null,
        "legalNameAr":null,"industry":null,"country":null,"currency":"EGP","email":null,
        "emailFromName":null,"emailReplyTo":null,"phone":null,"address":null,"addressEn":null,
        "addressAr":null,"cityAr":null,"taxId":null,"regNo":null,"financialYearStart":"01-01",
        "logoUrl":null,"teamSize":null,"slug":"sample","status":"active","canManage":true,
        "updatedAt":"2026-12-27T00:00:00Z","createdAt":"2026-12-01T00:00:00Z"}
        """
        let company = try await fixed(me, data: valid).companySettings(me.scope).get()
        #expect(company[.name] == "Sample Company" && company[.legalName].isEmpty && company.canManage)
        for (original, replacement) in [
            ("Sample Company", " "), ("EGP", "??"), ("2026-12-01T00:00:00Z", "yesterday"),
            (#""slug":"sample""#, #""slug":"""#), (#""status":"active""#, #""status":" ""#),
        ] {
            let malformed = valid.replacingOccurrences(of: original, with: replacement)
            let result = await fixed(me, data: malformed).companySettings(me.scope)
            #expect(result.failure?.kind == .unreachable)
        }
    }

    private func auditRow(id: String, at: String, action: String = "org.update", entity: String = "org") -> String {
        """
        {"id":"\(id)","action":"\(action)","actorId":null,"actorRole":null,"entity":"\(entity)","entityId":null,
        "summary":"Sample change","metadata":null,"at":"\(at)"}
        """
    }

    private func auditData(_ rows: [String], limit: Int = 2, offset: Int = 0, more: Bool = true) -> String {
        """
        {"items":[\(rows.joined(separator: ","))],"limit":\(limit),"offset":\(offset),"hasMore":\(more)}
        """
    }

    @Test func auditPagesMustBeCompleteForTheExactQuestionAndDistinctIDs() async throws {
        let me = try await SignedIn(.owner)
        let firstID = UUID().uuidString
        let first = auditRow(id: firstID, at: "2026-12-27T01:00:00Z")
        let second = auditRow(id: UUID().uuidString, at: "2026-12-27T00:00:00Z")
        let filter = AuditFilter(entity: "org", action: "org.update")
        let accepted = try await fixed(me, data: auditData([first, second]))
            .auditTrail(me.scope, filter: filter, limit: 2).get()
        #expect(accepted.entries.count == 2 && accepted.hasMore)
        let empty = try await fixed(me, data: auditData([], more: false))
            .auditTrail(me.scope, filter: filter, limit: 2).get()
        #expect(empty.entries.isEmpty && !empty.hasMore)
        let last = try await fixed(me, data: auditData([first], offset: 2, more: false))
            .auditTrail(me.scope, filter: filter, offset: 2, limit: 2).get()
        #expect(last.entries.count == 1 && !last.hasMore)
        let duplicate = first.replacingOccurrences(of: firstID, with: firstID.lowercased())
        let malformed = [
            auditData([first]), auditData([first, second], limit: 3), auditData([first, second], offset: 2),
            auditData([second, first]), auditData([first, duplicate]),
            auditData([first, second.replacingOccurrences(of: "org.update", with: "employee.archive")]),
            auditData([first, second.replacingOccurrences(of: #""entity":"org""#, with: #""entity":"person""#)]),
            auditData([first, second.replacingOccurrences(of: #""actorId":null"#, with: #""actorId":"bad-id""#)]),
        ]
        for body in malformed {
            let result = await fixed(me, data: body).auditTrail(me.scope, filter: filter, limit: 2)
            #expect(result.failure?.kind == .unreachable)
        }
    }

    @Test func supportMalformedTicketCannotBecomeAnOpenOrEmptyCase() async throws {
        let me = try await SignedIn(.owner)
        let id = UUID()
        let own = ticket(id: id, reporter: me.scope.userID)
        let empty = try await fixed(me, data: #"{"tickets":[],"canViewAll":false}"#)
            .supportTickets(me.scope, offset: 0).get()
        #expect(empty.tickets.isEmpty && !empty.hasMore)
        let valid = try await fixed(me, data: #"{"tickets":[\#(own)],"canViewAll":false}"#)
            .supportTickets(me.scope, offset: 0).get()
        #expect(valid.tickets.map(\.id) == [id] && !valid.canViewAll)
        for (original, replacement) in [
            ("Synthetic case\"", " \""), (#""status":"open""#, #""status":"""#),
            (#""updatedAt":"2026-12-27T00:00:00Z""#, #""updatedAt":"yesterday""#),
            (#""assigneeId":null"#, #""assigneeId":"bad-id""#),
        ] {
            let row = own.replacingOccurrences(of: original, with: replacement)
            let list = await fixed(me, data: #"{"tickets":[\#(row)],"canViewAll":false}"#)
                .supportTickets(me.scope, offset: 0)
            let thread = await fixed(me, data: #"{"ticket":\#(row),"messages":[]}"#)
                .supportThread(me.scope, id: id)
            #expect(list.failure?.kind == .unreachable && thread.failure?.kind == .unreachable)
        }
    }

    private func supportMessage(id: String, sender: String, at: String) -> String {
        #"{"id":"\#(id)","from":"\#(sender)","body":"Sample reply","createdAt":"\#(at)"}"#
    }

    @Test func supportThreadRejectsDuplicateOrInvalidSourceRowsInsteadOfRelabelingThem() async throws {
        let me = try await SignedIn(.owner)
        let id = UUID()
        let own = ticket(id: id, reporter: me.scope.userID)
        let firstID = UUID().uuidString
        let first = supportMessage(id: firstID, sender: "you", at: "2026-12-27T00:00:00Z")
        let second = supportMessage(id: UUID().uuidString, sender: "support", at: "2026-12-28T00:00:00Z")
        func read(_ rows: [String]) async -> Result<SupportThread, APIProblem> {
            await fixed(me, data: #"{"ticket":\#(own),"messages":[\#(rows.joined(separator: ","))]}"#)
                .supportThread(me.scope, id: id)
        }
        let answer = try await read([first, second]).get()
        #expect(answer.messages.map(\.isMine) == [true, false])
        #expect(try await read([]).get().messages.isEmpty)
        for rows in [
            [second, first], [first, first.replacingOccurrences(of: firstID, with: firstID.lowercased())],
            [first.replacingOccurrences(of: firstID, with: "invalid-id")],
            [second.replacingOccurrences(of: #""from":"support""#, with: #""from":"internal""#)],
        ] {
            let result = await read(rows)
            #expect(result.failure?.kind == .unreachable)
        }
    }

    @Test func nonPayrollReportsKeepUnavailableSeparateFromVerifiedZeroAndOtherParts() async throws {
        let me = try await SignedIn(.owner)
        let parts = """
        "attendance":{"month":"2026-12","days":[]},"hiringFunnel":{"stages":[]},
        "openRoles":{"total":0,"recruiters":[]},"hiringExportPolicy":{"funnel":"allowed"}
        """
        let read = try await fixed(me, data: #"{\#(parts),"unavailable":[]}"#)
            .reportCharts(me.scope, includePaidPayroll: false, includeHiringExportPolicy: true).get()
        #expect(read.attendance == [] && read.hiringFunnel == [] && read.openRoles?.total == 0)
        let refused = try await fixed(me, data: #"{\#(parts),"unavailable":["attendance","hiringFunnel"]}"#)
            .reportCharts(me.scope, includePaidPayroll: false, includeHiringExportPolicy: true).get()
        #expect(refused.attendance == nil && refused.hiringFunnel == nil && refused.openRoles?.total == 0)
        #expect(refused.unavailable == [.attendance, .hiringFunnel])
        #expect(refused.hiringExportPolicy?.status(for: .funnel) != .allowed && refused.paidPayroll == nil)
        let missingBoard = try await fixed(me, data: #"{\#(parts),"unavailable":["openRoles"]}"#)
            .reportCharts(me.scope, includePaidPayroll: false).get()
        #expect(missingBoard.openRoles == nil && missingBoard.attendance == [] && missingBoard.hiringFunnel == [])
    }

    @Test func nonPayrollChartsRejectDuplicateOrContradictorySourceCounts() async throws {
        let me = try await SignedIn(.owner)
        let recruiter = #"{"id":"\#(UUID())","name":"Sample","openRoles":1}"#
        let stage = #"{"key":"applied","label":"Applied","count":1}"#
        let day = #"{"date":"2026-12-01","present":0,"late":0,"missingCheckout":0,"onLeave":0,"expected":null}"#
        let malformed = [
            #""hiringFunnel":{"stages":[\#(stage),\#(stage)]}"#,
            #""openRoles":{"total":2,"recruiters":[\#(recruiter)]}"#,
            #""openRoles":{"total":2,"recruiters":[\#(recruiter),\#(recruiter)]}"#,
            #""openRoles":{"total":9007199254740992}"#,
            #""attendance":{"month":"2026-12","days":[\#(day),\#(day)]}"#,
            #""attendance":{"month":"2026-11","days":[\#(day)]}"#,
        ]
        for part in malformed {
            let result = await fixed(me, data: #"{\#(part),"unavailable":[]}"#)
                .reportCharts(me.scope, includePaidPayroll: false)
            #expect(result.failure?.kind == .unreachable)
        }
        let totalOnly = try await fixed(me, data: #"{"openRoles":{"total":2},"unavailable":[]}"#)
            .reportCharts(me.scope, includePaidPayroll: false).get()
        #expect(totalOnly.openRoles?.total == 2 && totalOnly.openRoles?.recruiters == nil)
    }
}
