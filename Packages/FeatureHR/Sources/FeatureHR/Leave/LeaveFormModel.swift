import CoreNetwork
import Foundation
import Observation

/// The dates, type and note of a leave request being written, with the server's count of working
/// days and the balance of the person it is for.
@MainActor
@Observable
public class LeaveDraft {
    public enum Quote: Equatable, Sendable {
        case counting
        case ready(LeaveWorkdays)
        case failed(APIProblem)
    }

    public enum DateProblem: Equatable, Sendable {
        case endBeforeStart
        case tooLong
        case outsideWindow
    }

    /// What one person may ask for themself. HR records past and future leave without these.
    public struct Limits: Equatable, Sendable {
        let daysBack: Int
        let monthsAhead: Int
        let longest: Int
    }

    /// The first argument is the colleague, or nil for one's own leave.
    typealias Count = @MainActor (UUID?, LeaveDay, LeaveDay) async -> Result<LeaveWorkdays, APIProblem>
    typealias Balances = @MainActor (UUID?, Int) async -> Result<LeaveBalances, APIProblem>

    public static let reasonLimit = 1000

    private struct Counted {
        let start: LeaveDay
        let end: LeaveDay
        var quote: Quote
    }

    public let context: HRFeatureContext
    public let today: LeaveDay
    /// Whose leave this is when it is not one's own.
    public var employeeID: UUID?
    public var typeID: UUID?
    public var start: LeaveDay {
        didSet {
            if end < start {
                end = start
            }
        }
    }

    public var end: LeaveDay
    public var reason = ""
    public private(set) var balances = LiveLoad<LeaveBalances>()
    private var quoted: Counted?
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private let limits: Limits?
    @ObservationIgnored private let count: Count
    @ObservationIgnored private let balanceReader: Balances

    init(
        context: HRFeatureContext, today: LeaveDay, limits: Limits?, count: @escaping Count,
        balances: @escaping Balances
    ) {
        self.context = context
        self.today = today
        self.limits = limits
        self.count = count
        balanceReader = balances
        start = today.nextLikelyWorkday
        end = today.nextLikelyWorkday
    }

    public var startRange: ClosedRange<Date> {
        guard let limits else { return .distantPast ... .distantFuture }
        return today.adding(days: -limits.daysBack).date ... today.adding(months: limits.monthsAhead).date
    }

    public var dateProblem: DateProblem? {
        if end < start {
            return .endBeforeStart
        }
        guard let limits else { return nil }
        if start < today.adding(days: -limits.daysBack) || start > today.adding(months: limits.monthsAhead) {
            return .outsideWindow
        }
        return start.span(to: end) > limits.longest ? .tooLong : nil
    }

    /// Only the count for the dates on screen. An answer for earlier dates is never used.
    public var quote: Quote {
        guard let quoted, quoted.start == start, quoted.end == end else { return .counting }
        return quoted.quote
    }

    public var workdays: LeaveWorkdays? {
        if case let .ready(value) = quote {
            return value
        }
        return nil
    }

    /// The balance of the chosen paid type, in the year the leave starts.
    public var balance: LeaveBalance? {
        guard let value = balances.value, value.year == start.year else { return nil }
        return value.items.first { $0.typeID == typeID }
    }

    public var isOverBalance: Bool {
        guard let balance, let workdays else { return false }
        return Decimal(workdays.workdays) > balance.remaining
    }

    public func chooseDefaultType(_ types: [LeaveType]) {
        if !types.contains(where: { $0.id == typeID }) {
            typeID = types.first?.id
        }
    }

    public func loadBalances() async {
        guard context.isCurrent() else { return }
        let year = start.year
        let stale = balances.value.map { $0.year != year } ?? false
        await context.noteEmployeeProblem(
            balances.load(fresh: stale) { await balanceReader(employeeID, year) }
        )
    }

    /// Waits for the person to stop changing dates, then asks. A newer question wins.
    public func loadQuote(debounce: Duration = .milliseconds(350)) async {
        let current = UUID()
        ticket = current
        let range = (start: start, end: end)
        guard dateProblem == nil else { return }
        quoted = Counted(start: range.start, end: range.end, quote: .counting)
        if debounce > .zero {
            try? await Task.sleep(for: debounce)
        }
        guard context.isCurrent(), !Task.isCancelled, ticket == current else { return }
        let result = await count(employeeID, range.start, range.end)
        guard context.isCurrent(), !Task.isCancelled, ticket == current else { return }
        switch result {
        case let .success(value):
            quoted?.quote = .ready(value)
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
            quoted?.quote = .failed(problem)
        }
    }

    /// Asks again for the count and the balance, for when the server says they moved.
    func recount() async {
        quoted = nil
        await loadQuote(debounce: .zero)
        await loadBalances()
    }

    func retireDraft() {
        ticket = UUID()
        quoted = nil
        balances = LiveLoad()
        reason = ""
        typeID = nil
    }

    /// Forgets the dates and the note.
    func restart() {
        reason = ""
        start = today.nextLikelyWorkday
        end = start
        quoted = nil
    }
}

/// The draft of one's own leave request. It lives as long as its page, so closing the sheet keeps it.
@MainActor
@Observable
public final class LeaveFormModel: LeaveDraft {
    /// The server refused because the schedule changed; the new count must be confirmed again.
    public private(set) var scheduleChanged = false
    public let write: SafeWrite<LeaveSubmission, LeaveReceipt>

    public init(context: HRFeatureContext, today: LeaveDay) {
        let api = context.ownAPI(.leave, requiring: [.leave])
        write = SafeWrite { submission, key in
            await api.createLeaveRequest(context.scope, key: key, submission)
        }
        super.init(
            context: context, today: today, limits: Limits(daysBack: 30, monthsAhead: 12, longest: 90),
            count: { await api.leaveWorkdays(context.scope, start: $1.key, end: $2.key) },
            balances: { await api.leaveBalances(context.scope, year: $1) }
        )
        _ = context.onRetirement { [weak self] in self?.retireOwnDraft() }
    }

    func retireOwnDraft() {
        write.retire()
        scheduleChanged = false
        retireDraft()
    }

    public var receipt: LeaveReceipt? {
        if case let .confirmed(receipt) = write.phase {
            return receipt
        }
        return nil
    }

    /// The server has the request. After a check there may be no receipt.
    public var isSent: Bool {
        write.isSaved
    }

    /// Nothing may be edited while a send is running or its fate is unknown.
    public var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    public var submission: LeaveSubmission? {
        guard context.admitsOwn(.leave, requiring: [.leave]), let typeID, dateProblem == nil, let workdays,
              workdays.workdays > 0, !isOverBalance,
              reason.count <= Self.reasonLimit
        else { return nil }
        let note = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return LeaveSubmission(
            typeID: typeID, startDate: start.key, endDate: end.key, reason: note.isEmpty ? nil : note,
            workdays: workdays.workdays, revision: workdays.revision
        )
    }

    public func send() async {
        guard context.admitsOwn(.leave, requiring: [.leave]),
              let submission = write.unconfirmedDraft ?? submission else { return }
        scheduleChanged = false
        await write.send(submission)
        if !write.isSaved {
            await handleRefusal(of: submission)
        }
    }

    /// A conflict may mean the count is old. Ask again and say so when it moved.
    public func handleRefusal(of submission: LeaveSubmission) async {
        guard case let .refused(problem) = write.phase else { return }
        context.noteEmployeeProblem(problem)
        guard problem.kind == .conflict else { return }
        await recount()
        if let workdays, workdays.revision != submission.revision || workdays.workdays != submission.workdays {
            scheduleChanged = true
        }
    }

    public func clearRefusal() {
        write.clear()
        scheduleChanged = false
    }

    /// The request was sent and its receipt has been seen.
    public func reset() {
        guard isSent else { return }
        write.clear()
        restart()
    }
}
