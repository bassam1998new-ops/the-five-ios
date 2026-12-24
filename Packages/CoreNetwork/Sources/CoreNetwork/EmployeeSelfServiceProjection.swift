#if DEBUG
import CoreAuth
import Foundation

/// Projections from real generated response types, invoked only by the isolated synthetic transport.
/// The request's subject cannot certify a live response that does not echo an employee identity.
enum EmployeeSelfServiceProjection {
    static func profile(
        _ payload: Components.Schemas.ProfileResponse,
        scope: SessionScope,
        includeEmployeeDetails: Bool
    ) -> EmployeeReadResult<OwnSelfProfile> {
        guard case let .success(identity) = EmployeeReadProjection.identity(payload, scope: scope) else {
            return .unavailable
        }
        let data = payload.data
        let employment = includeEmployeeDetails
            ? OwnEmploymentDetails(
                phone: clean(data.phone),
                jobTitle: clean(data.jobTitle),
                department: clean(data.department),
                emergencyName: clean(data.emergencyContact?.name),
                emergencyPhone: clean(data.emergencyContact?.phone)
            ) : nil
        return .success(OwnSelfProfile(
            scope: scope, name: clean(identity.displayName), email: clean(data.email),
            roleLabel: clean(identity.roleLabel), employmentDetails: employment
        ))
    }

    static func attendanceMonth(
        _ payload: Components.Schemas.AttendanceMeResponse,
        subject: OwnEmployeeSubject,
        requestedMonth: String
    ) -> EmployeeReadResult<OwnAttendanceMonth> {
        let data = payload.data
        guard payload.ok, data.month == requestedMonth, EmployeeDateKey.isMonth(requestedMonth) else {
            return .unavailable
        }
        var dates = Set<String>()
        var days: [OwnAttendanceDayValue] = []
        for row in data.days {
            guard EmployeeDateKey.isDay(row.date), row.date.hasPrefix(requestedMonth + "-"),
                  dates.insert(row.date).inserted, let status = clean(row.status)
            else { return .unavailable }
            days.append(OwnAttendanceDayValue(
                date: row.date, status: status,
                checkInAt: EmployeeDateKey.instant(row.checkInAt), checkOutAt: EmployeeDateKey.instant(row.checkOutAt),
                workedMinutes: minutes(row.workedMinutes.map { Double($0) }), placeName: clean(row.placeName)
            ))
        }
        // Explicit fixture numbers only; the intended backend has not proven numeric truth.
        let summary = OwnAttendanceSummary(
            present: minutes(Double(data.summary.present)), late: minutes(Double(data.summary.late)),
            absent: minutes(Double(data.summary.absent)), leave: minutes(Double(data.summary.leave)),
            totalMinutes: minutes(Double(data.summary.totalMinutes))
        )
        return .success(OwnAttendanceMonth(
            subject: subject, month: requestedMonth, summary: summary,
            days: days.sorted { $0.date > $1.date }, coverage: .limited
        ))
    }

    static func attendanceDay(
        _ payload: Components.Schemas.AttendanceMeDayResponse,
        subject: OwnEmployeeSubject,
        requestedDate: String
    ) -> EmployeeReadResult<OwnAttendanceDayDetail> {
        let data = payload.data
        guard payload.ok, data.date == requestedDate, EmployeeDateKey.isDay(data.date),
              let status = clean(data.status)
        else { return .unavailable }
        var ids = Set<String>()
        var events: [OwnAttendanceEvent] = []
        for event in data.events {
            guard let id = clean(event.id), id == event.id, ids.insert(id).inserted,
                  let kind = clean(event.kind)
            else { return .unavailable }
            events.append(OwnAttendanceEvent(
                id: id, kind: kind, recordedAt: EmployeeDateKey.instant(event.recordedAt),
                source: clean(event.source), placeName: clean(event.placeName)
            ))
        }
        let day = OwnAttendanceDayValue(
            date: data.date, status: status,
            checkInAt: EmployeeDateKey.instant(data.checkInAt), checkOutAt: EmployeeDateKey.instant(data.checkOutAt),
            workedMinutes: minutes(data.workedMinutes.map { Double($0) }), placeName: nil
        )
        return .success(OwnAttendanceDayDetail(
            subject: subject, day: day, events: events,
            correctionPending: data.correctionPending, coverage: .limited
        ))
    }

    static func documents(
        _ payload: Components.Schemas.DocumentsListResponse,
        subject: OwnEmployeeSubject
    ) -> EmployeeReadResult<OwnDocumentWindow> {
        guard payload.ok else { return .unavailable }
        var visited = Set<UUID>()
        var items: [OwnDocumentValue] = []
        for row in payload.data.items {
            guard let id = UUID(uuidString: String(describing: row.id)),
                  let employeeID = UUID(uuidString: String(describing: row.employeeId)),
                  employeeID == subject.employeeID, visited.insert(id).inserted,
                  let title = clean(row.title), let category = clean(row.category)
            else {
                // The broad route is not an own-only operation. Never salvage a foreign response.
                return .unavailable
            }
            items.append(OwnDocumentValue(
                id: id, employeeID: employeeID, title: title, category: category,
                issuedAt: validDocumentDate(row.issuedAt), expiresAt: validDocumentDate(row.expiresAt),
                createdAt: validDocumentDate(row.createdAt)
            ))
        }
        return .success(OwnDocumentWindow(subject: subject, items: items, coverage: .limited))
    }

    static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func minutes(_ value: Double?) -> EmployeeReadQuantity {
        guard let value, value.isFinite, value >= 0 else { return .unavailable }
        return .verified(value)
    }

    private static func validDocumentDate(_ raw: String?) -> String? {
        guard let raw, EmployeeDateKey.isDay(raw) || EmployeeDateKey.instant(raw) != nil else {
            return nil
        }
        return raw
    }
}

extension EmployeeSelfServiceProjection {
    static func payslips(
        _ payload: Components.Schemas.PayslipsMeResponse,
        subject: OwnEmployeeSubject,
        requestedYear: String
    ) -> EmployeeReadResult<OwnPayslipWindow> {
        guard payload.ok, EmployeeDateKey.isYear(requestedYear) else { return .unavailable }
        var visited = Set<UUID>()
        var items: [OwnPayslipSummary] = []
        for row in payload.data.items {
            guard let id = UUID(uuidString: String(describing: row.id)),
                  let runID = UUID(uuidString: String(describing: row.runId)),
                  visited.insert(id).inserted, EmployeeDateKey.isMonth(row.period),
                  row.period.hasPrefix(requestedYear + "-"), validCurrency(row.currency),
                  fixtureVisibleStatus(row.status)
            else { return .unavailable }
            items.append(OwnPayslipSummary(
                id: id, runID: runID, period: row.period, currency: row.currency, status: row.status,
                issuedAt: EmployeeDateKey.instant(row.issuedAt),
                gross: amount(row.grossAmount), deductions: amount(row.deductionsAmount), net: amount(row.netAmount),
                hasPdf: row.hasPdf, publication: .verifiedPublished
            ))
        }
        return .success(OwnPayslipWindow(
            subject: subject, year: requestedYear,
            items: items.sorted { $0.period > $1.period }, coverage: .limited
        ))
    }

    static func payslipDetail(
        _ payload: Components.Schemas.PayslipDetailResponse,
        subject: OwnEmployeeSubject,
        requestedID: UUID
    ) -> EmployeeReadResult<OwnPayslipDetail> {
        let row = payload.data
        guard payload.ok, let id = UUID(uuidString: String(describing: row.id)), id == requestedID,
              let runID = UUID(uuidString: String(describing: row.runId)),
              EmployeeDateKey.isMonth(row.period), validCurrency(row.currency), fixtureVisibleStatus(row.status)
        else { return .unavailable }
        let summary = OwnPayslipSummary(
            id: id, runID: runID, period: row.period, currency: row.currency, status: row.status,
            issuedAt: EmployeeDateKey.instant(row.issuedAt),
            gross: amount(row.grossAmount), deductions: amount(row.deductionsAmount), net: amount(row.netAmount),
            hasPdf: row.hasPdf, publication: .verifiedPublished
        )
        var earnings: [OwnPayslipLine] = []
        for line in row.earnings {
            guard line.kind == .earning, let label = clean(line.label) else { return .unavailable }
            earnings.append(OwnPayslipLine(label: label, amount: amount(line.amount)))
        }
        var deductions: [OwnPayslipLine] = []
        for line in row.deductions {
            guard line.kind == .deduction, let label = clean(line.label) else { return .unavailable }
            deductions.append(OwnPayslipLine(label: label, amount: amount(line.amount)))
        }
        return .success(OwnPayslipDetail(
            subject: subject, summary: summary, earnings: earnings, deductions: deductions,
            note: clean(row.note), coverage: .limited
        ))
    }

    private static func validCurrency(_ code: String) -> Bool {
        code.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil
    }

    /// The only admitted synthetic vocabulary. The actual schema is an open string,
    /// so these names do not certify employee visibility in a live response.
    private static func fixtureVisibleStatus(_ status: String) -> Bool {
        status == "paid" || status == "released"
    }

    private static func amount(_ value: Double) -> EmployeeReadQuantity {
        value.isFinite ? .verified(value) : .unavailable
    }
}
#endif
