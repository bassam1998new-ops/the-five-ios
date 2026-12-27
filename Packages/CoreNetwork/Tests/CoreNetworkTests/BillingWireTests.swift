import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

private struct BillingWireReply: ClientTransport {
    let contentType: String
    let bytes: Data

    func send(
        _: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        (.init(status: .ok, headerFields: [.contentType: contentType]), HTTPBody(bytes))
    }
}

@Suite("Generated billing history and PDF response validation")
struct BillingWireTests {
    private func api(_ me: SignedIn, contentType: String, bytes: Data) -> LiveAPI {
        LiveAPI(serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
                transport: BillingWireReply(contentType: contentType, bytes: bytes))
    }

    private func page(_ me: SignedIn, rows: [String], limit: Int = 24, offset: Int = 0, more: Bool = false) -> LiveAPI {
        let json = """
        {"ok":true,"data":{"invoices":[\(rows.joined(separator: ","))],"limit":\(limit),"offset":\(offset),
        "hasMore":\(more)},"meta":{"requestId":"qa","serverTime":"2026-12-26T00:00:00Z"}}
        """
        return api(me, contentType: "application/json", bytes: Data(json.utf8))
    }

    private func row(id: UUID = UUID()) -> String {
        """
        {"id":"\(id)","invoiceNumber":"SYNTHETIC","status":"paid","currency":"EGP","subtotalMinor":10000,
        "discountMinor":0,"taxMinor":0,"totalMinor":10000,"periodStart":null,"periodEnd":null,"dueAt":null,
        "paidAt":null,"issuedAt":"2026-12-26T00:00:00Z","memo":null,"hasPdf":true}
        """
    }

    @Test func wrongPageIdentityDuplicateIDsAndOversizedPageFailClosed() async throws {
        let me = try await SignedIn(.owner)
        let invoice = row()
        let valid = try await page(me, rows: [invoice], offset: 24).billingInvoices(me.scope, offset: 24).get()
        #expect(valid.invoices.count == 1 && !valid.hasMore && valid.nextOffset == nil)
        for invalid in [
            page(me, rows: [invoice], offset: 0), page(me, rows: [invoice], limit: 23, offset: 24),
            page(me, rows: [invoice, invoice], offset: 24),
            page(me, rows: (0 ..< 25).map { _ in row() }, offset: 24),
        ] {
            guard case let .failure(problem) = await invalid.billingInvoices(me.scope, offset: 24) else {
                Issue.record("Unverified billing page was accepted")
                continue
            }
            #expect(problem.kind == .unreachable)
        }
    }

    @Test func shortAndEmptyMappedPagesAdvanceByTheEchoedRawLimit() async throws {
        let me = try await SignedIn(.owner)
        let short = try await page(me, rows: (0 ..< 4).map { _ in row() }, more: true)
            .billingInvoices(me.scope, offset: 0).get()
        #expect(short.invoices.count == 4 && short.hasMore && short.nextOffset == 24)
        let empty = try await page(me, rows: [], offset: 24, more: true)
            .billingInvoices(me.scope, offset: 24).get()
        #expect(empty.invoices.isEmpty && empty.hasMore && empty.nextOffset == 48)
        let exhausted = try await page(me, rows: [], offset: 48)
            .billingInvoices(me.scope, offset: 48).get()
        #expect(exhausted.invoices.isEmpty && !exhausted.hasMore && exhausted.nextOffset == nil)

        // A positive continuation must fit the generated response's safe integer range.
        let lastOffset = 9_007_199_254_740_991 - 23
        let overflow = await page(me, rows: [], offset: lastOffset, more: true)
            .billingInvoices(me.scope, offset: lastOffset)
        #expect(overflow == .failure(APIProblem(.unreachable)))
    }

    @Test func PDFSignatureAndTailMustMatchTheGeneratedPDFBody() async throws {
        let me = try await SignedIn(.owner)
        let id = UUID()
        let pdf = PreviewHelp.sampleInvoicePDF()
        let valid = api(me, contentType: "application/pdf", bytes: pdf)
        #expect(try await valid.billingInvoicePDF(me.scope, id: id).get() == pdf)
        for (type, data) in [
            ("application/pdf", Data("%PDFx not a PDF".utf8)),
            ("application/pdf", Data("%PDF-1.4\n% Truncated invoice\n".utf8)),
            ("application/pdf", pdf + Data(repeating: 0, count: 1024)),
            ("application/pdf", Data()), ("text/html", pdf),
        ] {
            let invalid = api(me, contentType: type, bytes: data)
            guard case let .failure(problem) = await invalid.billingInvoicePDF(me.scope, id: id) else {
                Issue.record("Non-PDF response accepted")
                continue
            }
            #expect(problem.kind == .unreachable)
        }
    }
}

@MainActor
private final class BillingWireAdmission {
    var active = true
}

/// The actual generated billing operation reaches the synthetic server, then loses the local feature.
private struct BillingRetiringWire: ClientTransport {
    let server: PreviewServer
    let admission: BillingWireAdmission

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let result = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        await MainActor.run { admission.active = false }
        return result
    }
}

@MainActor
extension BillingWireTests {
    @Test func aRetiredLocalBillingAccessMakesNoGeneratedRead() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["billing"]))
        let admission = BillingWireAdmission()
        let access = me.api.billingReadAccess(me.scope) { admission.active }
        let before = await me.server.requests
        admission.active = false
        #expect(await access.summary().failure?.kind == .signedOut)
        #expect(await access.invoices(0).failure?.kind == .signedOut)
        #expect(await access.pdf(UUID(), BillingPDFRowCheck { true }).failure?.kind == .signedOut)
        #expect(await me.server.requests == before)
        #expect(await me.session.owns(me.scope))
    }

    @Test(arguments: [false, true])
    func retirementAtTheOriginalPDFResponseDropsItAndNeverRefreshes(unauthorized: Bool) async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["billing"]))
        let admission = BillingWireAdmission()
        let wire = BillingRetiringWire(server: me.server, admission: admission)
        let api = LiveAPI(serverURL: me.api.serverURL, network: me.api.network, authorization: me.api.authorization,
                          transport: wire)
        let access = api.billingReadAccess(me.scope) { admission.active }
        let invoiceID = try #require(UUID(uuidString: PreviewClock.id(7800)))
        if unauthorized {
            await me.server.failNext("/pdf", .refused(status: 401, code: "unauthenticated"))
        }
        let before = await me.server.requests.count
        #expect(await access.pdf(invoiceID, BillingPDFRowCheck { true }).failure?.kind == .signedOut)
        #expect(!admission.active)
        let actual = await Array(me.server.requests.dropFirst(before))
        #expect(actual == ["GET /v1/billing/invoices/\(invoiceID.uuidString.lowercased())/pdf"])
        #expect(await me.session.owns(me.scope))
    }
}
