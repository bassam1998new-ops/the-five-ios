import CoreAuth
import Foundation

/// The finance totals the server adds up. Amounts are kept exact.
public struct FinanceSummary: Sendable, Equatable {
    public let currency: String
    public let payrollRuns: Int
    public let finalizedRuns: Int
    public let gross: Decimal
    public let deductions: Decimal
    public let net: Decimal
    public let employerCost: Decimal
    public let invoices: Int
    public let paidInvoices: Decimal
    public let openInvoices: Decimal
    /// `yyyy-MM`. Nil while nothing has been paid.
    public let latestPaidPeriod: String?
}

public extension LiveAPI {
    func financeSummary(_ scope: SessionScope) async -> Result<FinanceSummary, APIProblem> {
        await read(scope) { client in
            let data = try await client.getFinanceSummary().ok.body.json.data
            let currency = data.currency
            guard currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else {
                throw APIProblem(.unreachable)
            }
            // Payroll totals are hundredths in every currency; invoices use the currency's own minor unit.
            func pay(_ minor: Int) throws -> Decimal {
                try payrollAmount(financeCount(minor))
            }
            func invoice(_ minor: Int) throws -> Decimal {
                try BillingWire.amount(financeCount(minor), currency)
            }
            if let period = data.latestPaidPeriod, !ServerDate.isMonth(period) {
                throw APIProblem(.unreachable)
            }
            return try FinanceSummary(
                currency: currency,
                payrollRuns: financeCount(data.payrollRunsCount),
                finalizedRuns: financeCount(data.finalizedRunsCount),
                gross: pay(data.grossTotalMinor),
                deductions: pay(data.deductionsTotalMinor),
                net: pay(data.netTotalMinor),
                employerCost: pay(data.employerCostTotalMinor),
                invoices: financeCount(data.invoicesCount),
                paidInvoices: invoice(data.paidInvoicesTotalMinor),
                openInvoices: invoice(data.openInvoicesTotalMinor),
                latestPaidPeriod: data.latestPaidPeriod
            )
        }
    }
}

private func financeCount(_ value: Int) throws -> Int {
    guard value >= 0 else { throw APIProblem(.unreachable) }
    return value
}
