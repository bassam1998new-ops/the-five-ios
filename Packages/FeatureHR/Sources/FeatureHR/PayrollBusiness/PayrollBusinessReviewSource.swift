#if DEBUG
import CoreAuth
import CoreNetwork
import Foundation

/// Explicit synthetic preview/test source. Never registered by the signed-in runtime.
public struct PayrollBusinessReviewSource: PayrollBusinessReadProviding {
    private let scope: SessionScope
    private let revision: UUID

    public init(scope: SessionScope, authorityRevision: UUID) {
        self.scope = scope
        revision = authorityRevision
    }

    public func read(
        area: PayrollBusinessArea, scope: SessionScope, authorityRevision: UUID,
        aggregateAmountsAllowed: Bool
    ) async -> PayrollBusinessResult {
        guard scope == self.scope, authorityRevision == revision else { return .authenticationRequired }
        let data = payload(area)
        return .success(.init(scope: scope, authorityRevision: revision,
                              payload: aggregateAmountsAllowed ? data : data.withoutAmounts,
                              provenance: .syntheticReview))
    }

    private func payload(_ area: PayrollBusinessArea) -> PayrollBusinessPayload {
        switch area {
        case .payrollOverview:
            .overview(.init(runs: .verified(3), employees: .verified(2), latest: runs.first))
        case .payrollRuns:
            .runs(.init(rows: runs, coverage: .complete))
        case .payrollHistory:
            .runs(.init(rows: runs.filter { $0.status == .paid }, coverage: .complete))
        case .payrollEmployees:
            .employees(.init(rows: employees, coverage: .complete))
        case .payrollSettings:
            .payrollSettings(.init(currency: "EGP", payday: 28))
        case .finance:
            .finance(.init(invoiceCount: .verified(2), paidInvoices: money(1_500_000), openInvoices: money(0)))
        case .reports:
            .reports(.init(rows: reports, coverage: .complete))
        case .companySettings:
            .company(.init(name: "Review workspace", industry: nil, country: nil, currency: "EGP"))
        case .billing:
            .billing(.init(planName: "Review plan", status: "active", renewalDate: "2027-02-01",
                           amount: .unavailable, invoices: .init(rows: invoices, coverage: .limited)))
        case .audit:
            .audit(.init(rows: [.init(id: "review-audit-1", actionLabel: "Review record", date: "2027-01-15")],
                         coverage: .limited))
        }
    }

    private var runs: [PayrollBusinessRun] {
        [
            .init(id: "00000000-0000-4000-8000-000000000101", period: "2027-01", status: .review,
                  employees: .verified(2), gross: money(2_700_000), deductions: money(300_000), net: money(2_400_000)),
            .init(id: "00000000-0000-4000-8000-000000000102", period: "2026-12", status: .paid,
                  employees: .verified(2), gross: money(2_600_000), deductions: money(200_000), net: money(2_400_000)),
            .init(id: "00000000-0000-4000-8000-000000000103", period: "2026-11", status: .paid,
                  employees: .unavailable, gross: .unavailable, deductions: .unavailable, net: .unavailable),
        ]
    }

    private var employees: [PayrollBusinessEmployee] {
        [
            .init(id: "00000000-0000-4000-8000-000000000201", displayName: "Review person A",
                  jobTitle: nil, teamLabel: nil),
            .init(id: "00000000-0000-4000-8000-000000000202", displayName: "Review person B",
                  jobTitle: nil, teamLabel: nil),
        ]
    }

    private var reports: [PayrollBusinessReport] {
        [
            .init(id: "review-report-count", key: .headcount, isAvailable: true, recordCount: .verified(2)),
            .init(id: "review-report-leave", key: .leaveRequests, isAvailable: false, recordCount: .unavailable),
        ]
    }

    private var invoices: [PayrollBusinessInvoice] {
        [
            .init(id: "00000000-0000-4000-8000-000000000301", number: "REVIEW-001", status: "paid",
                  issuedDate: "2027-01-01", total: money(0)),
        ]
    }

    private func money(_ value: Int64) -> PayrollBusinessAmount {
        PayrollBusinessMoney(minorUnits: value, currency: "EGP", fractionDigits: 2)
            .map { .verified($0) } ?? .unavailable
    }
}
#endif
