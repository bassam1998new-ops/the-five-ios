import CoreAuth
import Foundation

/// The finance totals the server adds up. Amounts arrive in minor units and are kept exact.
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
            let digits = try minorDigits(currency)
            func amount(_ minor: Int) throws -> Decimal {
                try Decimal(sign: .plus, exponent: -digits, significand: Decimal(financeCount(minor)))
            }
            if let period = data.latestPaidPeriod, !ServerDate.isMonth(period) {
                throw APIProblem(.unreachable)
            }
            return try FinanceSummary(
                currency: currency,
                payrollRuns: financeCount(data.payrollRunsCount),
                finalizedRuns: financeCount(data.finalizedRunsCount),
                gross: amount(data.grossTotalMinor),
                deductions: amount(data.deductionsTotalMinor),
                net: amount(data.netTotalMinor),
                employerCost: amount(data.employerCostTotalMinor),
                invoices: financeCount(data.invoicesCount),
                paidInvoices: amount(data.paidInvoicesTotalMinor),
                openInvoices: amount(data.openInvoicesTotalMinor),
                latestPaidPeriod: data.latestPaidPeriod
            )
        }
    }
}

private func financeCount(_ value: Int) throws -> Int {
    guard value >= 0 else { throw APIProblem(.unreachable) }
    return value
}

/// Decimal places of one unit of the currency, from ISO 4217. A guess here would move the point.
private func minorDigits(_ currency: String) throws -> Int {
    guard currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else {
        throw APIProblem(.unreachable)
    }
    if ["BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND"].contains(currency) {
        return 3
    }
    let whole = [
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG", "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF",
    ]
    if whole.contains(currency) {
        return 0
    }
    return 2
}
