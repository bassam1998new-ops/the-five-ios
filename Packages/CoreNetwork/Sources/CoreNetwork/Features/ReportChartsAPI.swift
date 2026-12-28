import CoreAuth
import Foundation

/// The website's reports, as it computes them. A report this person may not see is nil. One that
/// could not be read is in `unavailable`; neither is ever zeros.
public struct ReportCharts: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case attendance
        case paidPayroll
        case hiringFunnel
        case openRoles
    }

    public struct Day: Sendable, Equatable {
        /// `yyyy-MM-dd`.
        public let date: String
        public let present: Int
        public let late: Int
        public let missingCheckout: Int
        public let onLeave: Int
        /// Nil when the schedule is not known.
        public let expected: Int?
    }

    public struct PayMonth: Sendable, Equatable {
        /// `yyyy-MM`.
        public let period: String
        public let net: Decimal
        public let employerCost: Decimal
        public let payslips: Int
    }

    /// One currency. Currencies are never added together.
    public struct PaySeries: Sendable, Equatable, Identifiable {
        public let currency: String
        /// Only the months with pay.
        public let months: [PayMonth]

        public var id: String {
            currency
        }
    }

    public struct Payroll: Sendable, Equatable {
        /// The months covered, oldest first.
        public let periods: [String]
        public let series: [PaySeries]
    }

    public struct Stage: Sendable, Equatable {
        public let key: String
        public let label: String
        public let count: Int
    }

    public struct Recruiter: Sendable, Equatable {
        public let id: String
        public let name: String
        public let openRoles: Int
    }

    public struct OpenRoles: Sendable, Equatable {
        public let total: Int
        /// Nil when this person is not shown the recruiters.
        public let recruiters: [Recruiter]?
    }

    public let attendance: [Day]?
    public let paidPayroll: Payroll?
    public let hiringFunnel: [Stage]?
    public let openRoles: OpenRoles?
    public let unavailable: Set<Kind>
}

private func reportCount(_ value: Int) throws -> Int {
    guard value >= 0 else { throw APIProblem(.unreachable) }
    return value
}

private func reportPay(_ minor: Int) throws -> Decimal {
    try payrollAmount(reportCount(minor))
}

private func reportMonth(_ value: String) throws -> String {
    guard ServerDate.isMonth(value) else { throw APIProblem(.unreachable) }
    return value
}

public extension LiveAPI {
    func reportCharts(
        _ scope: SessionScope, includePaidPayroll: Bool
    ) async -> Result<ReportCharts, APIProblem> {
        await read(scope) { client in
            let data = try await client.getReportsCharts().ok.body.json.data
            let attendance = try data.attendance?.days.map { day in
                guard ServerDate.isDay(day.date) else { throw APIProblem(.unreachable) }
                return try ReportCharts.Day(
                    date: day.date, present: reportCount(day.present), late: reportCount(day.late),
                    missingCheckout: reportCount(day.missingCheckout), onLeave: reportCount(day.onLeave),
                    expected: day.expected.map(reportCount)
                )
            }
            let unavailable = Set(data.unavailable.compactMap { raw -> ReportCharts.Kind? in
                guard let kind = ReportCharts.Kind(rawValue: raw.rawValue),
                      includePaidPayroll || kind != .paidPayroll else { return nil }
                return kind
            })
            // The combined response may contain payroll figures for a different authorized purpose.
            // Never retain the protected component without its grant or when the server marks it unavailable,
            // even if a malformed response contains both the marker and a payload.
            let paidPayroll: ReportCharts.Payroll? = if includePaidPayroll, !unavailable.contains(.paidPayroll) {
                try data.paidPayroll.map { report in
                    try ReportCharts.Payroll(
                        periods: report.periods.map(reportMonth),
                        series: report.currencies.map { row in
                            try ReportCharts.PaySeries(currency: row.currency, months: row.months.map { paid in
                                try ReportCharts.PayMonth(
                                    period: reportMonth(paid.period), net: reportPay(paid.netMinor),
                                    employerCost: reportPay(paid.employerCostMinor),
                                    payslips: reportCount(paid.payslips)
                                )
                            })
                        }
                    )
                }
            } else {
                nil
            }
            let hiringFunnel = try data.hiringFunnel?.stages.map { stage in
                try ReportCharts.Stage(key: stage.key, label: stage.label, count: reportCount(stage.count))
            }
            let openRoles = try data.openRoles.map { report in
                try ReportCharts.OpenRoles(
                    total: reportCount(report.total),
                    recruiters: report.recruiters?.map { row in
                        try ReportCharts.Recruiter(id: row.id, name: row.name, openRoles: reportCount(row.openRoles))
                    }
                )
            }
            return ReportCharts(
                attendance: attendance, paidPayroll: paidPayroll, hiringFunnel: hiringFunnel, openRoles: openRoles,
                unavailable: unavailable
            )
        }
    }
}
