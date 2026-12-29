import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// Home reads the same things as the Leave and Payslips pages, and today's punches, each on its own.
@MainActor
@Observable
public final class EmployeeHomeModel {
    public let context: HRFeatureContext
    public let leave: LeaveModel
    public let payslips: PayslipsModel
    let workday: OwnWorkdayModel

    public private(set) var recordedDay = LiveLoad<AttendanceDayDetail>()

    public init(context: HRFeatureContext, today: LeaveDay = .today()) {
        self.context = context
        leave = LeaveModel(context: context, today: today)
        payslips = PayslipsModel(context: context)
        workday = OwnWorkdayModel(context: context)
        self.today = today
        _ = context.onRetirement { [weak self] in self?.recordedDay = LiveLoad() }
    }

    private let today: LeaveDay

    public var isLinked: Bool {
        context.isCurrent() && context.space == .employee && context.employeeID != nil
    }

    public var showsLeave: Bool {
        isLinked && context.can(.employee(.leave))
    }

    public var showsPayslips: Bool {
        isLinked && context.can(.employee(.payslips))
    }

    public var showsToday: Bool {
        context.admitsOwn(.attendance, requiring: [.home, .attendance])
    }

    /// The exact Cairo day returned by the own attendance endpoint, not company counts.
    public var todayAttendance: AttendanceDay? {
        showsToday ? recordedDay.value?.day : nil
    }

    /// The next approved leave that has not ended.
    public var nextLeave: LeaveRequest? {
        upcoming(leave.allRequests.filter { $0.status == .approved })
    }

    /// The earliest request still waiting for a decision.
    public var waitingLeave: LeaveRequest? {
        leave.allRequests.filter(\.status.isOpen).min { $0.startDate < $1.startDate }
    }

    public var latestPayslip: PayslipSummary? {
        payslips.payslips.value?.first
    }

    public var links: [HRSpaceDestination] {
        HRSpaceDestination.ordered(for: .employee).filter { $0 != .employee(.home) && context.can($0) }
    }

    public func load() async {
        async let leave: Void = loadLeave()
        async let payslips: Void = loadPayslips()
        async let today: Void = loadToday()
        async let schedule: Void = workday.load()
        _ = await (leave, payslips, today, schedule)
    }

    func loadToday() async {
        guard showsToday else { return }
        let load = recordedDay
        let api = context.ownAPI(.attendance, requiring: [.home, .attendance])
        let day = LeaveDay.today().key
        let problem = await load.load(fresh: true) { await api.myAttendanceDay(context.scope, day: day) }
        guard recordedDay === load, showsToday, !Task.isCancelled else { return }
        context.noteEmployeeProblem(problem)
    }

    private func loadLeave() async {
        if showsLeave {
            await leave.load()
        }
    }

    private func loadPayslips() async {
        if showsPayslips {
            await payslips.load()
        }
    }

    private func upcoming(_ requests: [LeaveRequest]) -> LeaveRequest? {
        requests.filter { $0.endDate >= today.key }.min { $0.startDate < $1.startDate }
    }
}
