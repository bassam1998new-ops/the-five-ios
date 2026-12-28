/// A part of the server that can be switched on or off. The raw value is its name in the server's
/// configuration answer. The app ignores names it does not know.
public enum HRServerFeature: String, CaseIterable, Sendable {
    case accessDecisions = "access_decisions"
    case accessRequests = "access_requests"
    case assets
    case attendance
    case attendanceTeam = "attendance_team"
    case audit
    case billing
    case calendar
    case checkin
    case company
    case correctionProof = "correction_proof"
    case dina
    case documents
    case finance
    case hiring
    case home
    case leave
    case leaveTeam = "leave_team"
    case payroll
    case payrollCalculate = "payroll_calculate"
    case payrollReopen = "payroll_reopen"
    case payslipPDF = "payslip_pdf"
    case payslips
    case people
    case projects
    case releaseNotes = "release_notes"
    case reportCharts = "report_charts"
    case reports
    case search
    case support
    case tasks
    case uploads

    /// The known features among the names the server says are on.
    public static func enabled(_ names: Set<String>) -> Set<Self> {
        Set(names.compactMap(Self.init))
    }
}
