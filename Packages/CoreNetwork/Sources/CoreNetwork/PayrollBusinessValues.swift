import CoreAuth
import Foundation

/// Native read destinations, not server permission names or inferred role grants.
public enum PayrollBusinessArea: String, CaseIterable, Hashable, Sendable {
    case payrollOverview, payrollEmployees, payrollRuns, payrollHistory, payrollSettings
    case finance, reports, companySettings, billing, audit
}

/// A count from a complete, authorized source. Absence is not zero.
public enum PayrollBusinessValue<Value: Equatable & Sendable>: Equatable, Sendable {
    case unavailable
    case restricted
    case verified(Value)
}

public struct PayrollBusinessMoney: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let minorUnits: Int64
    public let currency: String
    public let fractionDigits: Int

    /// Currency and scale are source facts, never inferred from the interface language.
    public init?(minorUnits: Int64, currency: String, fractionDigits: Int) {
        guard (-9_007_199_254_740_991 ... 9_007_199_254_740_991).contains(minorUnits),
              currency.utf8.count == 3, currency.utf8.allSatisfy({ (65 ... 90).contains($0) }),
              (0 ... 4).contains(fractionDigits)
        else { return nil }
        self.minorUnits = minorUnits
        self.currency = currency
        self.fractionDigits = fractionDigits
    }

    public var decimal: Decimal {
        var value = Decimal(minorUnits)
        for _ in 0 ..< fractionDigits {
            value /= 10
        }
        return value
    }

    public var description: String {
        "PayrollBusinessMoney(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

public typealias PayrollBusinessCount = PayrollBusinessValue<Int>
public typealias PayrollBusinessAmount = PayrollBusinessValue<PayrollBusinessMoney>

public enum PayrollBusinessCoverage: Equatable, Sendable {
    case complete
    case limited
}

public typealias PayrollBusinessRedacted = CustomDebugStringConvertible & CustomStringConvertible

public protocol PayrollBusinessRecord: Identifiable, Equatable, Sendable, PayrollBusinessRedacted where ID == String {
    var isValid: Bool { get }
}

public extension PayrollBusinessRecord {
    var description: String {
        "PayrollBusinessRecord(redacted)"
    }

    var debugDescription: String {
        description
    }
}

public struct PayrollBusinessPage<Row: PayrollBusinessRecord>: Equatable, Sendable, PayrollBusinessRedacted {
    public let rows: [Row]
    public let coverage: PayrollBusinessCoverage

    public init(rows: [Row], coverage: PayrollBusinessCoverage) {
        self.rows = rows
        self.coverage = coverage
    }

    public var isValid: Bool {
        rows.allSatisfy(\.isValid) && Set(rows.map(\.id)).count == rows.count
    }

    public var description: String {
        "PayrollBusinessPage(redacted)"
    }

    public var debugDescription: String {
        description
    }
}

/// Fixture/display run states; not a replacement for the missing generated server schema.
public enum PayrollBusinessRunStatus: String, CaseIterable, Hashable, Sendable {
    case draft, review, approved, paid, unavailable
}

public struct PayrollBusinessRun: PayrollBusinessRecord {
    public let id: String
    public let period: String
    public let status: PayrollBusinessRunStatus
    public let employees: PayrollBusinessCount
    public let gross: PayrollBusinessAmount
    public let deductions: PayrollBusinessAmount
    public let net: PayrollBusinessAmount

    public init(
        id: String, period: String, status: PayrollBusinessRunStatus, employees: PayrollBusinessCount,
        gross: PayrollBusinessAmount, deductions: PayrollBusinessAmount, net: PayrollBusinessAmount
    ) {
        self.id = id
        self.period = period
        self.status = status
        self.employees = employees
        self.gross = gross
        self.deductions = deductions
        self.net = net
    }

    public var isValid: Bool {
        let parts = period.split(separator: "-", omittingEmptySubsequences: false)
        guard UUID(uuidString: id) != nil, parts.count == 2, parts[0].utf8.count == 4,
              parts[1].utf8.count == 2, parts.allSatisfy({ $0.utf8.allSatisfy { (48 ... 57).contains($0) } }),
              let year = Int(parts[0]), (1 ... 9999).contains(year), let month = Int(parts[1]),
              (1 ... 12).contains(month), employees.validCount
        else { return false }
        let currencies = [gross, deductions, net].compactMap(\.verifiedMoney).map {
            "\($0.currency):\($0.fractionDigits)"
        }
        return Set(currencies).count <= 1
    }

    public var withoutAmounts: Self {
        .init(id: id, period: period, status: status, employees: employees,
              gross: .restricted, deductions: .restricted, net: .restricted)
    }
}

/// Directory metadata only. Compensation, bank details and private inputs are intentionally absent.
public struct PayrollBusinessEmployee: PayrollBusinessRecord {
    public let id: String
    public let displayName: String
    public let jobTitle: String?
    public let teamLabel: String?

    public init(id: String, displayName: String, jobTitle: String?, teamLabel: String?) {
        self.id = id
        self.displayName = displayName
        self.jobTitle = jobTitle
        self.teamLabel = teamLabel
    }

    public var isValid: Bool {
        UUID(uuidString: id) != nil && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum PayrollBusinessReportKey: String, CaseIterable, Hashable, Sendable {
    case headcount, payrollSummary = "payroll_summary", leaveRequests = "leave_requests"
    case projects, assets, tasks, auditTrail = "audit_trail"
}

public struct PayrollBusinessReport: PayrollBusinessRecord {
    public let id: String
    public let key: PayrollBusinessReportKey
    public let isAvailable: Bool
    public let recordCount: PayrollBusinessCount

    public init(id: String, key: PayrollBusinessReportKey, isAvailable: Bool, recordCount: PayrollBusinessCount) {
        self.id = id
        self.key = key
        self.isAvailable = isAvailable
        self.recordCount = recordCount
    }

    public var isValid: Bool {
        !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && recordCount.validCount
            && (isAvailable || recordCount == .unavailable)
    }
}

public struct PayrollBusinessInvoice: PayrollBusinessRecord {
    public let id: String
    public let number: String?
    public let status: String
    public let issuedDate: String?
    public let total: PayrollBusinessAmount

    public init(id: String, number: String?, status: String, issuedDate: String?, total: PayrollBusinessAmount) {
        self.id = id
        self.number = number
        self.status = status
        self.issuedDate = issuedDate
        self.total = total
    }

    public var isValid: Bool {
        UUID(uuidString: id) != nil && !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var withoutAmounts: Self {
        .init(id: id, number: number, status: status, issuedDate: issuedDate, total: .restricted)
    }
}

/// No actor identifiers, target identifiers, metadata, or free-text audit summaries.
public struct PayrollBusinessAuditEvent: PayrollBusinessRecord {
    public let id: String
    public let actionLabel: String
    public let date: String?

    public init(id: String, actionLabel: String, date: String?) {
        self.id = id
        self.actionLabel = actionLabel
        self.date = date
    }

    public var isValid: Bool {
        !id.isEmpty && !actionLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public extension PayrollBusinessValue where Value == Int {
    var validCount: Bool {
        switch self {
        case .unavailable, .restricted: true
        case let .verified(count): (0 ... 9_007_199_254_740_991).contains(count)
        }
    }
}

public extension PayrollBusinessValue where Value == PayrollBusinessMoney {
    var verifiedMoney: PayrollBusinessMoney? {
        if case let .verified(money) = self {
            return money
        }
        return nil
    }
}
