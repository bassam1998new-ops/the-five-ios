#if DEBUG
import CoreAuth
import Foundation

/// These projections prove the generated shape in synthetic tests, not server authority or data truth.
/// No candidate is returned as a PayrollBusinessSnapshot or published by the app.
enum PayrollBusinessCandidateProjection {
    static func company(
        _ payload: Components.Schemas.CompanySettingsResponse,
        scope: SessionScope
    ) -> PayrollBusinessContractCandidate {
        let data = payload.data
        guard payload.ok, let orgID = UUID(uuidString: scope.organizationID),
              UUID(uuidString: String(describing: data.id)) == orgID,
              !data.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .unavailable }
        return .company(.init(name: data.name, industry: data.industry, country: data.country, currency: data.currency))
    }

    static func finance(_ payload: Components.Schemas.FinanceSummaryResponse) -> PayrollBusinessContractCandidate {
        // Do not inspect or retain any Payroll fields in customer Finance.
        guard payload.ok else { return .unavailable }
        let totals = [
            payload.data.invoicesCount, payload.data.paidInvoicesTotalMinor,
            payload.data.openInvoicesTotalMinor,
        ]
        guard totals.allSatisfy(validNonnegative) else { return .unavailable }
        // The response does not certify the caller's organization or completeness/source truth.
        return .finance(.init(invoiceCount: .unavailable, paidInvoices: .unavailable, openInvoices: .unavailable))
    }

    static func reports(_ payload: Components.Schemas.ReportsListResponse) -> PayrollBusinessContractCandidate {
        guard payload.ok else { return .unavailable }
        var rows: [PayrollBusinessReport] = []
        for item in payload.data.reports {
            guard let key = PayrollBusinessReportKey(rawValue: item.key.rawValue),
                  item.recordCount.map(validNonnegative) ?? true else { return .unavailable }
            rows.append(.init(id: item.id, key: key, isAvailable: item.available, recordCount: .unavailable))
        }
        let page = PayrollBusinessPage(rows: rows, coverage: .limited)
        guard page.isValid, Set(rows.map(\.key)).count == rows.count else { return .unavailable }
        return .reports(page)
    }

    static func subscription(_ payload: Components.Schemas.BillingSummaryResponse) -> PayrollBusinessContractCandidate {
        let data = payload.data
        guard payload.ok, !data.planName.isEmpty, !data.status.isEmpty,
              data.amountMinor.map(validNonnegative) ?? true else { return .unavailable }
        // No checkout URLs, billing notes, account identifiers, or unverified usage/money.
        return .subscription(.init(planName: data.planName, status: data.status, renewalDate: nil,
                                   amount: .unavailable, invoices: nil))
    }

    static func invoices(
        _ payload: Components.Schemas.BillingInvoicesListResponse
    ) -> PayrollBusinessContractCandidate {
        let data = payload.data
        guard payload.ok, data.limit == 20, data.offset == 0,
              data.invoices.count <= data.limit else { return .unavailable }
        var rows: [PayrollBusinessInvoice] = []
        for item in data.invoices {
            // Never retain memo, PDF availability, URLs, or amounts without source proof.
            rows.append(.init(id: String(describing: item.id), number: nil, status: item.status,
                              issuedDate: nil, total: .unavailable))
        }
        let page = PayrollBusinessPage(rows: rows, coverage: .limited)
        return page.isValid ? .invoices(page) : .unavailable
    }

    static func audit(_ payload: Components.Schemas.AuditTrailResponse) -> PayrollBusinessContractCandidate {
        let data = payload.data
        guard payload.ok, data.limit == 20, data.offset == 0,
              data.items.count <= data.limit else { return .unavailable }
        // The raw action/summary/metadata are open fields, so retain no raw record data in this probe.
        return .auditDecodedWithoutRecords
    }

    private static func validNonnegative(_ value: Int) -> Bool {
        (0 ... 9_007_199_254_740_991).contains(value)
    }
}
#endif
