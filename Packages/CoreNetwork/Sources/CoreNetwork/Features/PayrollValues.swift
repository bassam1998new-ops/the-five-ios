import Foundation

public enum PayrollStatus: String, Sendable, CaseIterable, Hashable {
    case draft, reviewed, approved, paid, cancelled
}

/// The four steps the server accepts on a run.
public enum PayrollAction: String, Sendable, CaseIterable, Hashable {
    case submitReview = "submit_review"
    case approve
    case markPaid = "mark_paid"
    case cancel

    /// The steps the server's state rules allow. Who may take one is still the server's answer.
    public static func allowed(for status: PayrollStatus) -> [PayrollAction] {
        switch status {
        case .draft: [.submitReview, .cancel]
        case .reviewed: [.approve, .cancel]
        case .approved: [.markPaid]
        case .paid, .cancelled: []
        }
    }

    public var result: PayrollStatus {
        switch self {
        case .submitReview: .reviewed
        case .approve: .approved
        case .markPaid: .paid
        case .cancel: .cancelled
        }
    }
}

public struct PayrollRunSummary: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// `yyyy-MM`.
    public let period: String
    public let status: PayrollStatus
    public let currency: String
    public let people: Int
    public let net: Decimal
}

public struct PayrollHub: Sendable, Equatable {
    public let currency: String
    public let payDay: Int?
    public let enrolled: Int
    public let waitingForReview: Int
    public let waitingForApproval: Int
    public let latestPaidNet: Decimal?
    public let activeRun: PayrollRunSummary?
    public let recent: [PayrollRunSummary]
}

public struct PayrollRunsPage: Sendable, Equatable {
    public var items: [PayrollRunSummary]
    public var page: Int
    public var hasMore: Bool
    public let total: Int?

    public init(items: [PayrollRunSummary], page: Int, hasMore: Bool, total: Int? = nil) {
        self.items = items
        self.page = page
        self.hasMore = hasMore
        self.total = total
    }
}

public struct PayrollAmounts: Sendable, Hashable {
    public let gross: Decimal
    public let incomeTax: Decimal
    public let employeeInsurance: Decimal
    public let employerInsurance: Decimal
    public let martyrsFund: Decimal
    public let totalDeductions: Decimal
    public let net: Decimal
    public let employerCost: Decimal
}

public struct PayrollLine: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let employeeID: UUID
    public let name: String?
    public let code: String?
    public let jobTitle: String?
    public let branch: String?
    public let method: PayslipPaymentMethod?
    public let amounts: PayrollAmounts
    public let note: String?
}

enum PayrollCalculationTruth {
    static func isCurrent(inputVersion: Int, calculationVersion: Int?, state: String) -> Bool {
        guard let calculationVersion else { return false }
        return (1 ... 9_007_199_254_740_991).contains(inputVersion)
            && calculationVersion == inputVersion && state == "current"
    }
}

public struct PayrollRunDetail: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let period: String
    public let status: PayrollStatus
    public let currency: String
    /// Account ids. They are for comparing with the signed-in account, never for showing.
    public let createdBy: UUID?
    public let reviewedBy: UUID?
    public let approvedBy: UUID?
    public let reviewedAt: Date?
    public let approvedAt: Date?
    public let paidAt: Date?
    /// Exact input and calculation revisions already carried by the published server response.
    public let inputVersion: Int
    /// Which calculation these figures are. Nil when the run was never calculated.
    public let calculationVersion: Int?
    public let calculationState: String
    public let calculatedAt: Date?
    public let people: Int
    public let totals: PayrollAmounts
    public let lines: [PayrollLine]

    /// The current input version was actually calculated; a stale/failed/null version is not a receipt.
    public var hasCurrentCalculation: Bool {
        PayrollCalculationTruth.isCurrent(
            inputVersion: inputVersion, calculationVersion: calculationVersion, state: calculationState
        )
    }
}

public enum PayrollDeliveryStatus: Sendable, Equatable {
    case sent, delivered, pending, failed, bounced, other

    init(_ text: String) {
        self = switch text {
        case "sent": .sent
        case "delivered": .delivered
        case "pending": .pending
        case "failed": .failed
        case "bounced": .bounced
        default: .other
        }
    }
}

public struct PayrollDelivery: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable {
        public let id: UUID
        public let employeeID: UUID
        public let name: String?
        public let status: PayrollDeliveryStatus
        public let sentAt: Date?
    }

    public let runID: UUID
    public let period: String
    /// The delivery service counts only the rows it returned, not necessarily the whole run.
    public let total: Int
    public let sent: Int
    /// The server includes all unrecognized statuses in this bucket.
    public let pending: Int
    public let failed: Int
    public let items: [Item]
}

/// Payroll enrollment, not employment status or a promise that all payment details are ready.
public enum PayrollEnrollment: String, Sendable, Equatable {
    case confirmed
    case pending
    case needsReview = "needs_review"
    case excluded
    case unknown

    init(serverValue: String) {
        self = Self(rawValue: serverValue) ?? .unknown
    }
}

/// Only the calculation methods this client can name without guessing.
public enum PayrollProfileCalculation: String, Sendable, Equatable {
    case monthly
    case daily
    case hourly
    case unknown

    init(serverValue: String) {
        self = Self(rawValue: serverValue) ?? .unknown
    }
}

public struct PayrollEmployee: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let employeeID: UUID
    public let enrollment: PayrollEnrollment
    public let active: Bool
    /// The amount on this profile, not an effective-dated payroll calculation.
    public let baseSalary: Decimal
    public let currency: String
    public let method: PayslipPaymentMethod
    public let calculation: PayrollProfileCalculation
    /// A calendar date, if present. This does not describe a scheduled salary change.
    public let effectiveFrom: String?
    public let updatedAt: Date
}

public struct PayrollEmployeesPage: Sendable, Equatable {
    public let items: [PayrollEmployee]
    public let page: Int
    public let hasMore: Bool
    /// Profile count, not the count of every employee. Nil when the server has no exact count.
    public let total: Int?

    public init(items: [PayrollEmployee], page: Int, hasMore: Bool, total: Int?) {
        self.items = items
        self.page = page
        self.hasMore = hasMore
        self.total = total
    }
}

public struct PayrollSettings: Sendable, Equatable {
    public var calcMode: String
    public var workingDaysBasis: String
    public var dailyHours: Decimal
    public var requiredMonthlyHours: Decimal?
    public var payDay: Int?
    public var attendanceSource: String
    public var attendanceClosingDay: Int?
    public var autoUnpaidLeave: Bool
    public var paymentMethods: [String]
    public var payslipLanguage: String?
}

/// Only what is set is sent. The service has no way to clear a saved day or hours from the app.
public struct PayrollSettingsChange: Sendable, Equatable {
    public var calcMode: String?
    public var workingDaysBasis: String?
    public var dailyHours: Decimal?
    public var requiredMonthlyHours: Decimal?
    public var payDay: Int?
    public var attendanceClosingDay: Int?
    public var autoUnpaidLeave: Bool?
    public var paymentMethods: [String]?
    public var payslipLanguage: String?
    /// Saved values to unset. A nil above only means "not changed".
    public var removed: Set<Removable> = []

    public enum Removable: String, Sendable {
        case requiredMonthlyHours, payDay, attendanceClosingDay, payslipLanguage
    }

    public init() {}

    public var isEmpty: Bool {
        self == PayrollSettingsChange()
    }
}

public struct PayrollRunReceipt: Sendable, Equatable {
    public let id: UUID
    public let period: String
    public let currency: String
}

public struct PayrollActionReceipt: Sendable, Equatable {
    public let id: UUID
    public let status: PayrollStatus
}

/// The payroll service counts every amount in hundredths of the currency unit, whatever the currency,
/// and stores two decimals. Dividing by the currency's own minor unit would move the point.
func payrollAmount(_ minor: Int) -> Decimal {
    Decimal(sign: minor < 0 ? .minus : .plus, exponent: -2, significand: Decimal(minor.magnitude))
}
