import CoreAuth
import Foundation

/// A caller's local invoice-row fence. It cannot grant server or feature authority.
public struct BillingPDFRowCheck: Sendable {
    private let current: @MainActor @Sendable () -> Bool

    public init(_ current: @escaping @MainActor @Sendable () -> Bool) {
        self.current = current
    }

    @MainActor
    func allows() -> Bool { current() }
}

/// Only the admitted billing reads. No authority to change plans, purchase or make payments.
public struct BillingReadAccess: Sendable {
    public let summary: @Sendable () async -> Result<BillingSummary, APIProblem>
    public let invoices: @Sendable (Int) async -> Result<BillingInvoicePage, APIProblem>
    /// The requested row must remain current through credential preparation and every wire attempt.
    public let pdf: @Sendable (UUID, BillingPDFRowCheck) async -> Result<Data, APIProblem>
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
            pdf: { id, rowIsCurrent in
                let document = locallyAdmitted { whileAdmitted() && rowIsCurrent.allows() }
                return await document.billingInvoicePDF(scope, id: id)
            },
            scopeIsCurrent: { await guarded.billingScopeIsCurrent(scope) }
        )
    }
}
