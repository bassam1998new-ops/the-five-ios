import CoreAuth
import Foundation

public struct ReportEntry: Sendable, Equatable, Identifiable {
    public enum Key: String, Sendable, CaseIterable {
        case headcount
        case payrollSummary = "payroll_summary"
        case leaveRequests = "leave_requests"
        case projects
        case assets
        case tasks
        case auditTrail = "audit_trail"
    }

    public enum Category: String, Sendable, CaseIterable {
        case people
        case finance
        case operations
        case compliance
    }

    public let id: String
    public let key: Key
    public let category: Category
    /// Nil when the server does not count this one.
    public let records: Int?
    public let isAvailable: Bool
}

public extension LiveAPI {
    func reports(_ scope: SessionScope) async -> Result<[ReportEntry], APIProblem> {
        await read(scope) { client in
            let response = try await client.listReports().ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let rows = try response.data.reports.map { row in
                guard let key = ReportEntry.Key(rawValue: row.key.rawValue),
                      let category = ReportEntry.Category(rawValue: row.category.rawValue),
                      row.recordCount.map({ $0 >= 0 }) ?? true
                else { throw APIProblem(.unreachable) }
                return try ReportEntry(
                    id: employeeText(row.id), key: key, category: category,
                    records: row.available ? row.recordCount : nil,
                    isAvailable: row.available
                )
            }
            guard Set(rows.map(\.id)).count == rows.count,
                  Set(rows.map(\.key.rawValue)).count == rows.count else { throw APIProblem(.unreachable) }
            return rows
        }
    }
}
