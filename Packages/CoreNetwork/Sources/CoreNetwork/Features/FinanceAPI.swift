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
    /// Only a count: the server adds invoice amounts across currencies, so those sums mean nothing.
    public let invoices: Int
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
            // Payroll totals are hundredths in every currency.
            func pay(_ minor: Int) throws -> Decimal {
                try payrollAmount(financeCount(minor))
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
                latestPaidPeriod: data.latestPaidPeriod
            )
        }
    }
}

private func financeCount(_ value: Int) throws -> Int {
    guard value >= 0 else { throw APIProblem(.unreachable) }
    return value
}
