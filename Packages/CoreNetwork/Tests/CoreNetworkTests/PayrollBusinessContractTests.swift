import CoreAuth
@testable import CoreNetwork
import CoreObservability
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

struct PayrollBusinessContractTests {
    @Test func moneyUsesExactMinorUnitsAndSpecifiedScale() throws {
        let value = try #require(PayrollBusinessMoney(minorUnits: 1234, currency: "EGP", fractionDigits: 2))
        #expect(value.decimal == Decimal(string: "12.34"))
        #expect(PayrollBusinessMoney(minorUnits: Int64.max, currency: "EGP", fractionDigits: 2) == nil)
        #expect(PayrollBusinessMoney(minorUnits: 0, currency: "", fractionDigits: 2) == nil)
        #expect(PayrollBusinessMoney(minorUnits: 10, currency: "EGP", fractionDigits: 9) == nil)
    }

    @Test func heldLiveBusinessAPIDoesNotEnableReads() async {
        let scope = makeScope()
        let api = PayrollBusinessReadAPI(authorization: PayrollContractAuthorization(scope))
        for area in PayrollBusinessArea.allCases {
            #expect(await api.read(area: area, scope: scope, authorityRevision: UUID(),
                                   aggregateAmountsAllowed: true) == .unavailable)
        }
        #expect(await api.read(area: .finance, scope: makeScope(), authorityRevision: UUID(),
                               aggregateAmountsAllowed: true) == .authenticationRequired)
    }

    @Test func generatedFinanceCandidateDoesNotPublishPayrollOrInventVerifiedZero() async throws {
        let scope = makeScope()
        let transport = PayrollContractTransport(json: financeFixture)
        let probe = try PayrollBusinessGeneratedCandidate(serverURL: #require(URL(string: "https://example.invalid")),
                                                          network: NetworkClient(observability: Observability()),
                                                          scope: scope,
                                                          authorization: PayrollContractAuthorization(scope),
                                                          transport: transport)
        // No generated Payroll call without a declared response schema.
        #expect(await probe.probe(.payrollRuns) == .unavailable)
        #expect(await transport.operationIDs().isEmpty)
        let response = await probe.probe(.finance)
        guard case let .finance(candidate) = response else { Issue.record("Expected typed fixture only"); return }
        #expect(candidate.invoiceCount == .unavailable)
        #expect(candidate.paidInvoices == .unavailable)
        #expect(candidate.openInvoices == .unavailable)
        #expect(await transport.operationIDs() == ["getFinanceSummary"])
    }

    @Test func reportsCandidateRetainsNoUnverifiedCounts() throws {
        let response = try JSONDecoder().decode(Components.Schemas.ReportsListResponse.self,
                                                from: Data(reportsFixture.utf8))
        guard case let .reports(candidate) = PayrollBusinessCandidateProjection.reports(response) else {
            Issue.record("Expected typed fixture only")
            return
        }
        #expect(candidate.coverage == .limited)
        #expect(candidate.rows.first?.key == .headcount)
        #expect(candidate.rows.first?.recordCount == .unavailable)
    }

    @Test func companyCandidateRejectsForeignOrganizationAndIgnoresEditFlag() throws {
        let scope = makeScope()
        let response = try JSONDecoder().decode(Components.Schemas.CompanySettingsResponse.self,
                                                from: Data(companyFixture.utf8))
        guard case let .company(candidate) = PayrollBusinessCandidateProjection.company(response, scope: scope) else {
            Issue.record("Expected matching company fixture")
            return
        }
        #expect(candidate.name == "Fixture company")
        #expect(PayrollBusinessCandidateProjection.company(response, scope: makeScope(org: "foreign")) == .unavailable)
    }

    @Test func billingInvoiceCandidateDropsAllFinancialValuesAndRawMemo() async throws {
        let scope = makeScope()
        let transport = PayrollContractTransport(json: invoiceFixture)
        let probe = try PayrollBusinessGeneratedCandidate(
            serverURL: #require(URL(string: "https://example.invalid")),
            network: NetworkClient(observability: Observability()),
            scope: scope, authorization: PayrollContractAuthorization(scope), transport: transport
        )
        guard case let .invoices(candidate) = await probe.probeBillingInvoices() else {
            Issue.record("Expected generated invoice fixture only")
            return
        }
        #expect(candidate.coverage == .limited)
        #expect(candidate.rows.first?.total == .unavailable)
        #expect(candidate.rows.first?.number == nil)
        #expect(candidate.rows.first?.issuedDate == nil)
        #expect(await transport.operationIDs() == ["listBillingInvoices"])
    }

    @Test func auditCandidateRetainsNoActionMetadataOrSubjectRecords() async throws {
        let scope = makeScope()
        let transport = PayrollContractTransport(json: auditFixture)
        let probe = try PayrollBusinessGeneratedCandidate(
            serverURL: #require(URL(string: "https://example.invalid")),
            network: NetworkClient(observability: Observability()),
            scope: scope, authorization: PayrollContractAuthorization(scope), transport: transport
        )
        #expect(await probe.probe(.audit) == .auditDecodedWithoutRecords)
        #expect(await transport.operationIDs() == ["listAuditTrail"])
    }

    private func makeScope(org: String = "00000000-0000-4000-8000-000000000010") -> SessionScope {
        .init(userID: "fixture-user", sessionID: "fixture-session", organizationID: org,
              personID: "fixture-person", generation: UUID())
    }

    private let financeFixture = #"""
    {"ok":true,"data":{"currency":"EGP","payrollRunsCount":1,"finalizedRunsCount":1,"grossTotalMinor":3000,
    "netTotalMinor":2000,"deductionsTotalMinor":1000,"employerCostTotalMinor":4000,"invoicesCount":0,
    "paidInvoicesTotalMinor":0,"openInvoicesTotalMinor":0,"latestPaidPeriod":null},
    "meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#

    private let reportsFixture = #"""
    {"ok":true,"data":{"reports":[{"id":"fixture-report","key":"headcount","title":"Fixture title",
    "category":"people","recordCount":0,"available":true}]},
    "meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#

    private let invoiceFixture = #"""
    {"ok":true,"data":{"invoices":[{"id":"00000000-0000-4000-8000-000000000011",
    "invoiceNumber":"REVIEW-01","status":"paid","currency":"EGP","subtotalMinor":0,"discountMinor":0,
    "taxMinor":0,"totalMinor":0,"periodStart":null,"periodEnd":null,"dueAt":null,"paidAt":null,
    "issuedAt":"2026-12-23T00:00:00Z","memo":"Synthetic review memo","hasPdf":true}],
    "limit":20,"offset":0,"hasMore":false},
    "meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#

    private let auditFixture = #"""
    {"ok":true,"data":{"items":[{"id":"fixture-event","action":"fixture-action","actorId":"fixture-actor",
    "actorRole":null,"entity":"fixture-kind","entityId":"fixture-target","summary":"Synthetic review summary",
    "metadata":{"fixture":"synthetic"},"at":"2026-12-23T00:00:00Z"}],
    "limit":20,"offset":0,"hasMore":false},
    "meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#

    private let companyFixture = #"""
    {"ok":true,"data":{"id":"00000000-0000-4000-8000-000000000010","name":"Fixture company",
    "legalName":null,"legalNameAr":null,"industry":null,"country":null,"currency":"EGP","email":null,
    "emailFromName":null,"emailReplyTo":null,"phone":null,"address":null,"addressEn":null,"addressAr":null,
    "cityAr":null,"taxId":null,"regNo":null,"financialYearStart":"2026-01-01","logoUrl":null,"teamSize":null,
    "slug":"fixture","status":"active","updatedAt":"2026-01-01T00:00:00Z","createdAt":"2026-01-01T00:00:00Z",
    "canManage":true},"meta":{"requestId":"fixture-request","serverTime":"2026-12-23T00:00:00Z"}}
    """#
}

private actor PayrollContractAuthorization: SessionAuthorizationProviding {
    let scope: SessionScope
    let revision = UUID()

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        value == scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        guard scope == self.scope else { throw SessionError.staleSession }
        return .init(scope: scope, accessToken: "synthetic", revision: revision)
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError.unavailable
    }

    func rejectCredential(_ rejected: SessionCredential) async {}
}

private actor PayrollContractTransport: ClientTransport {
    private let json: String
    private var operations: [String] = []

    init(json: String) {
        self.json = json
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        operations.append(operationID)
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }

    func operationIDs() -> [String] {
        operations
    }
}
