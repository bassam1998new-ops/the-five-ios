import CoreAuth
import Foundation

public struct PayrollBusinessOverview: Equatable, Sendable {
    public let runs: PayrollBusinessCount
    public let employees: PayrollBusinessCount
    public let latest: PayrollBusinessRun?

    public init(runs: PayrollBusinessCount, employees: PayrollBusinessCount, latest: PayrollBusinessRun?) {
        self.runs = runs
        self.employees = employees
        self.latest = latest
    }
}

public struct PayrollBusinessSettings: Equatable, Sendable {
    public let currency: String?
    public let payday: Int?

    public init(currency: String?, payday: Int?) {
        self.currency = currency
        self.payday = payday
    }
}

/// Customer finance only. Payroll amounts do not belong to this surface.
public struct PayrollBusinessFinance: Equatable, Sendable {
    public let invoiceCount: PayrollBusinessCount
    public let paidInvoices: PayrollBusinessAmount
    public let openInvoices: PayrollBusinessAmount

    public init(
        invoiceCount: PayrollBusinessCount,
        paidInvoices: PayrollBusinessAmount, openInvoices: PayrollBusinessAmount
    ) {
        self.invoiceCount = invoiceCount
        self.paidInvoices = paidInvoices
        self.openInvoices = openInvoices
    }
}

/// Minimal public-facing workspace details; no address, contact or tax identifiers.
public struct PayrollBusinessCompany: Equatable, Sendable {
    public let name: String
    public let industry: String?
    public let country: String?
    public let currency: String?

    public init(name: String, industry: String?, country: String?, currency: String?) {
        self.name = name
        self.industry = industry
        self.country = country
        self.currency = currency
    }
}

/// Workspace subscription billing is independent of customer finance and payroll.
public struct PayrollBusinessBilling: Equatable, Sendable {
    public let planName: String
    public let status: String
    public let renewalDate: String?
    public let amount: PayrollBusinessAmount
    public let invoices: PayrollBusinessPage<PayrollBusinessInvoice>?

    public init(
        planName: String, status: String, renewalDate: String?, amount: PayrollBusinessAmount,
        invoices: PayrollBusinessPage<PayrollBusinessInvoice>?
    ) {
        self.planName = planName
        self.status = status
        self.renewalDate = renewalDate
        self.amount = amount
        self.invoices = invoices
    }
}

public enum PayrollBusinessPayload: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    case overview(PayrollBusinessOverview)
    case runs(PayrollBusinessPage<PayrollBusinessRun>)
    case employees(PayrollBusinessPage<PayrollBusinessEmployee>)
    case payrollSettings(PayrollBusinessSettings)
    case finance(PayrollBusinessFinance)
    case reports(PayrollBusinessPage<PayrollBusinessReport>)
    case company(PayrollBusinessCompany)
    case billing(PayrollBusinessBilling)
    case audit(PayrollBusinessPage<PayrollBusinessAuditEvent>)

    public var description: String {
        "PayrollBusinessPayload(redacted)"
    }

    public var debugDescription: String {
        description
    }

    public func isValid(for area: PayrollBusinessArea) -> Bool {
        switch (area, self) {
        case let (.payrollOverview, .overview(data)):
            data.runs.validCount && data.employees.validCount && (data.latest?.isValid ?? true)
                && (data.runs != .verified(0) || data.latest == nil)
        case let (.payrollRuns, .runs(page)), let (.payrollHistory, .runs(page)):
            page.isValid
        case let (.payrollEmployees, .employees(page)):
            page.isValid
        case let (.payrollSettings, .payrollSettings(data)):
            data.payday.map { (1 ... 31).contains($0) } ?? true
        case let (.finance, .finance(data)):
            data.invoiceCount.validCount
                && Set([data.paidInvoices, data.openInvoices].compactMap(\.verifiedMoney).map {
                    "\($0.currency):\($0.fractionDigits)"
                }).count <= 1
        case let (.reports, .reports(page)):
            page.isValid && Set(page.rows.map(\.key)).count == page.rows.count
        case let (.companySettings, .company(data)):
            !data.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case let (.billing, .billing(data)):
            !data.planName.isEmpty && !data.status.isEmpty && (data.invoices?.isValid ?? true)
        case let (.audit, .audit(page)):
            page.isValid
        default:
            false
        }
    }

    /// A read grant does not grant aggregate amounts. Retire them before storing/observing the payload.
    public var withoutAmounts: Self {
        switch self {
        case let .overview(data):
            .overview(.init(runs: data.runs, employees: data.employees, latest: data.latest?.withoutAmounts))
        case let .runs(page):
            .runs(.init(rows: page.rows.map(\.withoutAmounts), coverage: page.coverage))
        case let .finance(data):
            .finance(.init(invoiceCount: data.invoiceCount, paidInvoices: .restricted, openInvoices: .restricted))
        case let .billing(data):
            .billing(.init(planName: data.planName, status: data.status, renewalDate: data.renewalDate,
                           amount: .restricted, invoices: data.invoices.map {
                               .init(rows: $0.rows.map(\.withoutAmounts), coverage: $0.coverage)
                           }))
        default:
            self
        }
    }
}

public enum PayrollBusinessProvenance: Equatable, Sendable {
    case verifiedSource
    case syntheticReview
}

/// A trusted source must positively bind this response to the original session and grant revision.
/// The existing generated business responses do not supply this proof and are held.
public struct PayrollBusinessSnapshot: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let scope: SessionScope
    public let authorityRevision: UUID
    public let payload: PayrollBusinessPayload
    public let provenance: PayrollBusinessProvenance

    public init(
        scope: SessionScope, authorityRevision: UUID, payload: PayrollBusinessPayload,
        provenance: PayrollBusinessProvenance
    ) {
        self.scope = scope
        self.authorityRevision = authorityRevision
        self.payload = payload
        self.provenance = provenance
    }

    public var description: String {
        "PayrollBusinessSnapshot(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public enum PayrollBusinessResult: Equatable, Sendable {
    case success(PayrollBusinessSnapshot)
    case authenticationRequired
    case denied
    case unavailable
}

public protocol PayrollBusinessReadProviding: Sendable {
    func read(area: PayrollBusinessArea, scope: SessionScope, authorityRevision: UUID,
              aggregateAmountsAllowed: Bool) async -> PayrollBusinessResult
}

/// Fail closed in the live application. The pinned Payroll operations have no typed response body;
/// the other operations still lack positively verified current authority and complete source proof.
public struct PayrollBusinessReadAPI: PayrollBusinessReadProviding {
    private let authorization: any SessionAuthorizationProviding

    public init(authorization: any SessionAuthorizationProviding) {
        self.authorization = authorization
    }

    public func read(
        area: PayrollBusinessArea, scope: SessionScope, authorityRevision: UUID,
        aggregateAmountsAllowed: Bool
    ) async -> PayrollBusinessResult {
        guard await authorization.isCurrent(scope) else { return .authenticationRequired }
        return .unavailable
    }
}
