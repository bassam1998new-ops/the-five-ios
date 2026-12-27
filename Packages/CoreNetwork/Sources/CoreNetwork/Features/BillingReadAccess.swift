import CoreAuth
import Foundation

/// Only the admitted billing reads. No authority to change plans, purchase or make payments.
public struct BillingReadAccess: Sendable {
    public let summary: @Sendable () async -> Result<BillingSummary, APIProblem>
    public let invoices: @Sendable (Int) async -> Result<BillingInvoicePage, APIProblem>
    public let pdf: @Sendable (UUID) async -> Result<Data, APIProblem>
    public let scopeIsCurrent: @Sendable () async -> Bool
}

public extension LiveAPI {
    func billingReadAccess(
        _ scope: SessionScope, whileAdmitted: @escaping @MainActor @Sendable () -> Bool
    ) -> BillingReadAccess {
        let guarded = locallyAdmitted(whileAdmitted)
        return BillingReadAccess(
            summary: { await guarded.billingSummary(scope) },
            invoices: { await guarded.billingInvoices(scope, offset: $0) },
            pdf: { await guarded.billingInvoicePDF(scope, id: $0) },
            scopeIsCurrent: { await guarded.billingScopeIsCurrent(scope) }
        )
    }
}
