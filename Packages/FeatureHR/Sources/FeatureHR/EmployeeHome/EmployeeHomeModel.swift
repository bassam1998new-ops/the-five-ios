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

    private let attendance = LiveLoad<TodayAttendance?>()

    public init(context: HRFeatureContext, today: LeaveDay = .today()) {
        self.context = context
        leave = LeaveModel(context: context, today: today)
        payslips = PayslipsModel(context: context)
        self.today = today
    }

    private let today: LeaveDay

    public var isLinked: Bool {
        context.employeeID != nil
    }

    public var showsLeave: Bool {
        isLinked && context.can(.employee(.leave))
    }

    public var showsPayslips: Bool {
        isLinked && context.can(.employee(.payslips))
    }

    public var showsToday: Bool {
        isLinked && context.features.isSuperset(of: ["home", "attendance"])
    }

    /// Nil until the server has something to show for today.
    public var todayAttendance: TodayAttendance? {
        showsToday ? attendance.value ?? nil : nil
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

    public static let linkOrder: [HRSpaceDestinationLink] = [
        .init(destination: .employee(.leave), titleKey: "space.route.leave", symbol: "calendar"),
        .init(destination: .employee(.payslips), titleKey: "space.route.payslips", symbol: "banknote"),
        .init(destination: .employee(.attendance), titleKey: "space.route.attendance", symbol: "clock"),
        .init(destination: .employee(.checkIn), titleKey: "space.route.checkIn", symbol: "location"),
        .init(destination: .employee(.documents), titleKey: "space.route.documents", symbol: "doc.text"),
        .init(destination: .employee(.me), titleKey: "space.me", symbol: "person"),
    ]

    public var links: [HRSpaceDestinationLink] {
        Self.linkOrder.filter { context.can($0.destination) }
    }

    public func load() async {
        async let leave: Void = loadLeave()
        async let payslips: Void = loadPayslips()
        async let today: Void = loadToday()
        _ = await (leave, payslips, today)
    }

    private func loadToday() async {
        guard showsToday, let employeeID = context.employeeID else { return }
        await context.noteEmployeeProblem(attendance.load { [context] in
            await context.api.todayAttendance(context.scope, employeeID: employeeID)
        })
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
