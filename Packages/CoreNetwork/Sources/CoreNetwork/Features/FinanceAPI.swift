import CoreAuth
import Foundation

/// Paid payroll of one month, as the server adds it up. Amounts are kept exact.
public struct FinanceSummary: Sendable, Equatable {
    /// One currency. Currencies are never added together.
    public struct Total: Sendable, Equatable, Identifiable {
        public let currency: String
        public let payslips: Int
        public let gross: Decimal
        public let deductions: Decimal
        public let net: Decimal
        public let employerCost: Decimal

        public var id: String {
            currency
        }
    }

    /// `yyyy-MM`.
    public let period: String
    public let totals: [Total]
    /// `yyyy-MM`. Nil while nothing has been paid.
    public let latestPaidPeriod: String?
}

public extension LiveAPI {
    /// Nil asks for the current month.
    func financeSummary(_ scope: SessionScope, period: String? = nil) async -> Result<FinanceSummary, APIProblem> {
        await read(scope) { client in
            let data = try await client.getFinanceSummary(query: .init(period: period)).ok.body.json.data
            guard ServerDate.isMonth(data.period),
                  data.latestPaidPeriod.map(ServerDate.isMonth) ?? true
            else { throw APIProblem(.unreachable) }
            let totals = try data.totals.map { row in
                guard row.currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil, row.payslips >= 0
                else { throw APIProblem(.unreachable) }
                // Payroll totals are hundredths in every currency.
                func pay(_ minor: Int) throws -> Decimal {
                    guard minor >= 0 else { throw APIProblem(.unreachable) }
                    return payrollAmount(minor)
                }
                return try FinanceSummary.Total(
                    currency: row.currency,
                    payslips: row.payslips,
                    gross: pay(row.grossTotalMinor),
                    deductions: pay(row.deductionsTotalMinor),
                    net: pay(row.netTotalMinor),
                    employerCost: pay(row.employerCostTotalMinor)
                )
            }
            return FinanceSummary(period: data.period, totals: totals, latestPaidPeriod: data.latestPaidPeriod)
        }
    }
}
