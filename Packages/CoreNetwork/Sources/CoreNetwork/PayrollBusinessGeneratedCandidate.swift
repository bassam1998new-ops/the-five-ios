#if DEBUG
import CoreAuth
import Foundation
import OpenAPIRuntime

/// Synthetic transport diagnostics only. Deliberately cannot conform to the trusted read provider.
/// A generated decoder or a matching organization ID is not a grant or completeness proof.
enum PayrollBusinessContractCandidate: Equatable, Sendable {
    case company(PayrollBusinessCompany)
    case finance(PayrollBusinessFinance)
    case reports(PayrollBusinessPage<PayrollBusinessReport>)
    case subscription(PayrollBusinessBilling)
    case invoices(PayrollBusinessPage<PayrollBusinessInvoice>)
    case auditDecodedWithoutRecords
    case denied, authenticationRequired, unavailable
}

struct PayrollBusinessGeneratedCandidate {
    private let client: Client
    private let scope: SessionScope
    private let authorization: any SessionAuthorizationProviding

    init(
        serverURL: URL, network: NetworkClient, scope: SessionScope,
        authorization: any SessionAuthorizationProviding, transport: any ClientTransport
    ) {
        self.scope = scope
        self.authorization = authorization
        client = network.generatedScopedClient(serverURL: serverURL, scope: scope,
                                               authorization: authorization, transport: transport)
    }

    func probe(_ area: PayrollBusinessArea) async -> PayrollBusinessContractCandidate {
        switch area {
        case .payrollOverview, .payrollEmployees, .payrollRuns, .payrollHistory, .payrollSettings:
            // The pinned Payroll operations do not declare response content. No manual decoding or request.
            return .unavailable
        default: break
        }
        guard await authorization.prepareRead(for: scope) else { return .authenticationRequired }
        do {
            let result = try await read(area)
            return await authorization.isCurrent(scope) ? result : .authenticationRequired
        } catch {
            return await authorization.isCurrent(scope) ? .unavailable : .authenticationRequired
        }
    }

    private func read(_ area: PayrollBusinessArea) async throws -> PayrollBusinessContractCandidate {
        switch area {
        case .companySettings: try await company()
        case .finance: try await finance()
        case .reports: try await reports()
        case .billing: try await subscription()
        case .audit: try await audit()
        default: .unavailable
        }
    }

    private func company() async throws -> PayrollBusinessContractCandidate {
        switch try await client.getCompanySettings(.init()) {
        case let .ok(ok): try PayrollBusinessCandidateProjection.company(ok.body.json, scope: scope)
        case .unauthorized: .authenticationRequired
        case .forbidden: .denied
        default: .unavailable
        }
    }

    private func finance() async throws -> PayrollBusinessContractCandidate {
        switch try await client.getFinanceSummary(.init()) {
        case let .ok(ok): try PayrollBusinessCandidateProjection.finance(ok.body.json)
        case .unauthorized: .authenticationRequired
        case .forbidden: .denied
        default: .unavailable
        }
    }

    private func reports() async throws -> PayrollBusinessContractCandidate {
        switch try await client.listReports(.init()) {
        case let .ok(ok): try PayrollBusinessCandidateProjection.reports(ok.body.json)
        case .unauthorized: .authenticationRequired
        default: .unavailable
        }
    }

    private func subscription() async throws -> PayrollBusinessContractCandidate {
        switch try await client.getBillingSummary(.init()) {
        case let .ok(ok): try PayrollBusinessCandidateProjection.subscription(ok.body.json)
        case .unauthorized: .authenticationRequired
        case .forbidden: .denied
        default: .unavailable
        }
    }

    private func audit() async throws -> PayrollBusinessContractCandidate {
        switch try await client.listAuditTrail(.init(query: .init(limit: 20, offset: 0))) {
        case let .ok(ok): try PayrollBusinessCandidateProjection.audit(ok.body.json)
        case .unauthorized: .authenticationRequired
        case .forbidden: .denied
        default: .unavailable
        }
    }

    func probeBillingInvoices() async -> PayrollBusinessContractCandidate {
        guard await authorization.prepareRead(for: scope) else { return .authenticationRequired }
        do {
            let response = try await client.listBillingInvoices(.init(query: .init(limit: 20, offset: 0)))
            guard await authorization.isCurrent(scope) else { return .authenticationRequired }
            switch response {
            case let .ok(ok): return try PayrollBusinessCandidateProjection.invoices(ok.body.json)
            case .unauthorized: return .authenticationRequired
            case .forbidden: return .denied
            default: return .unavailable
            }
        } catch {
            return await authorization.isCurrent(scope) ? .unavailable : .authenticationRequired
        }
    }
}
#endif
