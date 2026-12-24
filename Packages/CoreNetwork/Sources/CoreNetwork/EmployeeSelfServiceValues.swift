import CoreAuth
import Foundation

/// Protected read projections must never appear in diagnostics as their contents.
public protocol EmployeePrivateReadValue: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {}

public extension EmployeePrivateReadValue {
    var description: String {
        "EmployeeSelfServiceValue(redacted)"
    }

    var debugDescription: String {
        description
    }
}

public struct OwnEmployeeSubject: EmployeePrivateReadValue {
    public let scope: SessionScope
    public let employeeID: UUID

    public init(scope: SessionScope, employeeID: UUID) {
        self.scope = scope
        self.employeeID = employeeID
    }
}

public enum EmployeeDataCoverage: Equatable, Sendable {
    /// The source did not certify every row in the requested range.
    case limited
    /// Only an authoritative complete response may assert emptiness.
    case complete
}

public enum EmployeeDateKey {
    /// Date-only keys are Gregorian calendar dates, never timestamps shifted by the device time zone.
    public static func isDay(_ value: String) -> Bool {
        guard value.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    public static func isMonth(_ value: String) -> Bool {
        isDay(value + "-01")
    }

    public static func isYear(_ value: String) -> Bool {
        isDay(value + "-01-01")
    }

    /// Actual instant only. A malformed or timezone-less value is not guessed.
    public static func instant(_ value: String?) -> Date? {
        guard let value,
              value.range(
                  of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$"#,
                  options: .regularExpression
              ) != nil,
              isDay(String(value.prefix(10)))
        else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

public struct OwnAttendanceSummary: EmployeePrivateReadValue {
    public let present: EmployeeReadQuantity
    public let late: EmployeeReadQuantity
    public let absent: EmployeeReadQuantity
    public let leave: EmployeeReadQuantity
    public let totalMinutes: EmployeeReadQuantity

    public init(
        present: EmployeeReadQuantity, late: EmployeeReadQuantity, absent: EmployeeReadQuantity,
        leave: EmployeeReadQuantity, totalMinutes: EmployeeReadQuantity
    ) {
        self.present = present
        self.late = late
        self.absent = absent
        self.leave = leave
        self.totalMinutes = totalMinutes
    }
}

public struct OwnAttendanceDayValue: EmployeePrivateReadValue, Identifiable {
    public var id: String {
        date
    }

    public let date: String
    public let status: String
    public let checkInAt: Date?
    public let checkOutAt: Date?
    public let workedMinutes: EmployeeReadQuantity
    public let placeName: String?

    public init(
        date: String, status: String, checkInAt: Date?, checkOutAt: Date?,
        workedMinutes: EmployeeReadQuantity, placeName: String?
    ) {
        self.date = date
        self.status = status
        self.checkInAt = checkInAt
        self.checkOutAt = checkOutAt
        self.workedMinutes = workedMinutes
        self.placeName = placeName
    }
}

public struct OwnAttendanceMonth: EmployeePrivateReadValue {
    public let subject: OwnEmployeeSubject
    public let month: String
    public let summary: OwnAttendanceSummary?
    public let days: [OwnAttendanceDayValue]
    public let coverage: EmployeeDataCoverage

    public init(
        subject: OwnEmployeeSubject, month: String, summary: OwnAttendanceSummary?,
        days: [OwnAttendanceDayValue], coverage: EmployeeDataCoverage
    ) {
        self.subject = subject
        self.month = month
        self.summary = summary
        self.days = days
        self.coverage = coverage
    }
}

public struct OwnAttendanceEvent: EmployeePrivateReadValue, Identifiable {
    public let id: String
    public let kind: String
    public let recordedAt: Date?
    public let source: String?
    public let placeName: String?

    public init(id: String, kind: String, recordedAt: Date?, source: String?, placeName: String?) {
        self.id = id
        self.kind = kind
        self.recordedAt = recordedAt
        self.source = source
        self.placeName = placeName
    }
}

public struct OwnAttendanceDayDetail: EmployeePrivateReadValue {
    public let subject: OwnEmployeeSubject
    public let day: OwnAttendanceDayValue
    public let events: [OwnAttendanceEvent]
    public let correctionPending: Bool?
    public let coverage: EmployeeDataCoverage

    public init(
        subject: OwnEmployeeSubject, day: OwnAttendanceDayValue, events: [OwnAttendanceEvent],
        correctionPending: Bool?, coverage: EmployeeDataCoverage
    ) {
        self.subject = subject
        self.day = day
        self.events = events
        self.correctionPending = correctionPending
        self.coverage = coverage
    }
}

public enum EmployeePayslipPublication: Equatable, Sendable {
    case verifiedPublished
    case unverified
}

public struct OwnPayslipSummary: EmployeePrivateReadValue, Identifiable {
    public let id: UUID
    public let runID: UUID
    public let period: String
    public let currency: String
    public let status: String
    public let issuedAt: Date?
    public let gross: EmployeeReadQuantity
    public let deductions: EmployeeReadQuantity
    public let net: EmployeeReadQuantity
    public let hasPdf: Bool?
    /// Independently established publication for this employee; never infer it from a display status.
    public let publication: EmployeePayslipPublication

    public init(
        id: UUID, runID: UUID, period: String, currency: String, status: String, issuedAt: Date?,
        gross: EmployeeReadQuantity, deductions: EmployeeReadQuantity, net: EmployeeReadQuantity, hasPdf: Bool?,
        publication: EmployeePayslipPublication
    ) {
        self.id = id
        self.runID = runID
        self.period = period
        self.currency = currency
        self.status = status
        self.issuedAt = issuedAt
        self.gross = gross
        self.deductions = deductions
        self.net = net
        self.hasPdf = hasPdf
        self.publication = publication
    }
}

public struct OwnPayslipWindow: EmployeePrivateReadValue {
    public let subject: OwnEmployeeSubject
    public let year: String
    public let items: [OwnPayslipSummary]
    public let coverage: EmployeeDataCoverage

    public init(
        subject: OwnEmployeeSubject, year: String, items: [OwnPayslipSummary], coverage: EmployeeDataCoverage
    ) {
        self.subject = subject
        self.year = year
        self.items = items
        self.coverage = coverage
    }
}

public struct OwnPayslipLine: EmployeePrivateReadValue {
    public let label: String
    public let amount: EmployeeReadQuantity

    public init(label: String, amount: EmployeeReadQuantity) {
        self.label = label
        self.amount = amount
    }
}

public struct OwnPayslipDetail: EmployeePrivateReadValue {
    public let subject: OwnEmployeeSubject
    public let summary: OwnPayslipSummary
    public let earnings: [OwnPayslipLine]
    public let deductions: [OwnPayslipLine]
    public let note: String?
    public let coverage: EmployeeDataCoverage

    public init(
        subject: OwnEmployeeSubject, summary: OwnPayslipSummary, earnings: [OwnPayslipLine],
        deductions: [OwnPayslipLine], note: String?, coverage: EmployeeDataCoverage
    ) {
        self.subject = subject
        self.summary = summary
        self.earnings = earnings
        self.deductions = deductions
        self.note = note
        self.coverage = coverage
    }
}

public struct OwnDocumentValue: EmployeePrivateReadValue, Identifiable {
    public let id: UUID
    public let employeeID: UUID
    public let title: String
    public let category: String
    /// Source may supply a date-only key or a real timestamp; never guess its meaning.
    public let issuedAt: String?
    public let expiresAt: String?
    public let createdAt: String?

    public init(
        id: UUID, employeeID: UUID, title: String, category: String,
        issuedAt: String?, expiresAt: String?, createdAt: String?
    ) {
        self.id = id
        self.employeeID = employeeID
        self.title = title
        self.category = category
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.createdAt = createdAt
    }
}

public struct OwnDocumentWindow: EmployeePrivateReadValue {
    public let subject: OwnEmployeeSubject
    public let items: [OwnDocumentValue]
    public let coverage: EmployeeDataCoverage

    public init(subject: OwnEmployeeSubject, items: [OwnDocumentValue], coverage: EmployeeDataCoverage) {
        self.subject = subject
        self.items = items
        self.coverage = coverage
    }
}

public struct OwnEmploymentDetails: EmployeePrivateReadValue {
    public let phone: String?
    public let jobTitle: String?
    public let department: String?
    public let emergencyName: String?
    public let emergencyPhone: String?

    public init(
        phone: String?, jobTitle: String?, department: String?,
        emergencyName: String?, emergencyPhone: String?
    ) {
        self.phone = phone
        self.jobTitle = jobTitle
        self.department = department
        self.emergencyName = emergencyName
        self.emergencyPhone = emergencyPhone
    }
}

public struct OwnSelfProfile: EmployeePrivateReadValue {
    public let scope: SessionScope
    public let name: String?
    public let email: String?
    public let roleLabel: String?
    /// Omitted for limited Work Space and any account-only grant.
    public let employmentDetails: OwnEmploymentDetails?

    public init(
        scope: SessionScope, name: String?, email: String?, roleLabel: String?,
        employmentDetails: OwnEmploymentDetails?
    ) {
        self.scope = scope
        self.name = name
        self.email = email
        self.roleLabel = roleLabel
        self.employmentDetails = employmentDetails
    }
}
