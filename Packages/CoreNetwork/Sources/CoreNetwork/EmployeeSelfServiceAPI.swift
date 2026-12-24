import CoreAuth
import Foundation

public protocol EmployeeSelfServiceAPIProviding: Sendable {
    func profile(scope: SessionScope, includeEmployeeDetails: Bool) async -> EmployeeReadResult<OwnSelfProfile>
    func attendanceMonth(subject: OwnEmployeeSubject, month: String) async -> EmployeeReadResult<OwnAttendanceMonth>
    func attendanceDay(subject: OwnEmployeeSubject, date: String) async -> EmployeeReadResult<OwnAttendanceDayDetail>
    func payslips(subject: OwnEmployeeSubject, year: String) async -> EmployeeReadResult<OwnPayslipWindow>
    func payslipDetail(subject: OwnEmployeeSubject, id: UUID) async -> EmployeeReadResult<OwnPayslipDetail>
    func documents(subject: OwnEmployeeSubject) async -> EmployeeReadResult<OwnDocumentWindow>
}

/// Explicit live hold until the server publishes and verifies the typed actor/space/domain contract.
/// This provider has no endpoint, credentials or transport. Never fall back to a legacy route.
public struct HeldEmployeeSelfServiceAPI: EmployeeSelfServiceAPIProviding {
    public init() {}

    public func profile(scope: SessionScope, includeEmployeeDetails: Bool) async -> EmployeeReadResult<OwnSelfProfile> {
        .unavailable
    }

    public func attendanceMonth(subject: OwnEmployeeSubject,
                                month: String) async -> EmployeeReadResult<OwnAttendanceMonth>
    {
        .unavailable
    }

    public func attendanceDay(subject: OwnEmployeeSubject,
                              date: String) async -> EmployeeReadResult<OwnAttendanceDayDetail>
    {
        .unavailable
    }

    public func payslips(subject: OwnEmployeeSubject, year: String) async -> EmployeeReadResult<OwnPayslipWindow> {
        .unavailable
    }

    public func payslipDetail(subject: OwnEmployeeSubject, id: UUID) async -> EmployeeReadResult<OwnPayslipDetail> {
        .unavailable
    }

    public func documents(subject: OwnEmployeeSubject) async -> EmployeeReadResult<OwnDocumentWindow> {
        .unavailable
    }
}
