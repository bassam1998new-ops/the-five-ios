import CoreNetwork
import Foundation

enum EmployeeSelfServiceValidation {
    static func listState<Value: Equatable & Sendable>(
        _ value: Value, count: Int, coverage: EmployeeDataCoverage
    ) -> EmployeeReadState<Value> {
        guard count > 0 else { return coverage == .complete ? .empty : .unavailable }
        return .content(value)
    }

    static func attendance(_ window: OwnAttendanceMonth) -> Bool {
        EmployeeDateKey.isMonth(window.month)
            && Set(window.days.map(\.date)).count == window.days.count
            && window.days.allSatisfy { day in
                EmployeeDateKey.isDay(day.date) && day.date.hasPrefix(window.month + "-") && validDay(day)
            }
    }

    static func dayDetail(_ detail: OwnAttendanceDayDetail) -> Bool {
        validDay(detail.day)
            && Set(detail.events.map(\.id)).count == detail.events.count
            && detail.events.allSatisfy {
                !$0.id.isEmpty && !$0.kind.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
    }

    private static func validDay(_ day: OwnAttendanceDayValue) -> Bool {
        EmployeeDateKey.isDay(day.date) && !day.status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func payslips(_ window: OwnPayslipWindow) -> Bool {
        EmployeeDateKey.isYear(window.year)
            && Set(window.items.map(\.id)).count == window.items.count
            && window.items.allSatisfy {
                validPayslip($0) && $0.period.hasPrefix(window.year + "-")
            }
    }

    private static func validPayslip(_ item: OwnPayslipSummary) -> Bool {
        item.publication == .verifiedPublished
            && EmployeeDateKey.isMonth(item.period)
            && item.currency.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil
            && !item.status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func detail(_ detail: OwnPayslipDetail, matches item: OwnPayslipSummary) -> Bool {
        validPayslip(detail.summary)
            && detail.summary.id == item.id
            && detail.summary.runID == item.runID
            && detail.summary.period == item.period
            && detail.summary.currency == item.currency
    }

    static func documents(_ window: OwnDocumentWindow) -> Bool {
        Set(window.items.map(\.id)).count == window.items.count
            && window.items.allSatisfy { item in
                item.employeeID == window.subject.employeeID
                    && !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !item.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
    }
}
