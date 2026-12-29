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

    private struct QuoteSubject: Equatable {
        let employee: UUID?
        let start: LeaveDay
        let end: LeaveDay
    }

    private struct BalanceSubject: Equatable {
        let employee: UUID?
        let year: Int
    }

    private struct Counted {
        let subject: QuoteSubject
        var quote: Quote
    }

    struct ReviewStamp: Equatable {
        let selection: UUID
        let quote: UUID
        let balances: UUID
    }

    public let context: HRFeatureContext
    public let today: LeaveDay
    /// Whose leave this is when it is not one's own.
    public var employeeID: UUID? {
        didSet {
            guard employeeID != oldValue else { return }
            reason = ""
            invalidateQuote()
            invalidateBalances()
            selectionChanged()
        }
    }

    public var typeID: UUID? {
        didSet {
            if typeID != oldValue { selectionChanged() }
        }
    }

    public var start: LeaveDay {
        didSet {
            guard start != oldValue else { return }
            invalidateQuote()
            if start.year != oldValue.year { invalidateBalances() }
            selectionChanged()
            if end < start {
                end = start
            }
        }
    }

    public var end: LeaveDay {
        didSet {
            guard end != oldValue else { return }
            invalidateQuote()
            selectionChanged()
        }
    }

    public var reason = ""
    public private(set) var balances = LiveLoad<LeaveBalances>()
    private var quoted: Counted?
    private var balanced: BalanceSubject?
    private var selection = UUID()
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private var balanceTicket = UUID()
    @ObservationIgnored var onSelectionChanged: (@MainActor () -> Void)?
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

    private var quoteSubject: QuoteSubject { QuoteSubject(employee: employeeID, start: start, end: end) }
    private var balanceSubject: BalanceSubject { BalanceSubject(employee: employeeID, year: start.year) }

    private func selectionChanged() {
        selection = UUID()
        onSelectionChanged?()
    }

    private func invalidateQuote() {
        ticket = UUID()
        quoted = nil
    }

    private func invalidateBalances() {
        balanceTicket = UUID()
        balanced = nil
        balances.retire()
    }

    /// Only the count for the exact subject and dates on screen. ABA changes invalidate its ticket.
    public var quote: Quote {
        guard context.isCurrent(), let quoted, quoted.subject == quoteSubject else { return .counting }
        return quoted.quote
    }

    public var workdays: LeaveWorkdays? {
        if case let .ready(value) = quote {
            return value
        }
        return nil
    }

    /// Current successful balance evidence for the selected subject/year, not a retained old load.
    var hasCurrentBalances: Bool {
        context.isCurrent() && balanced == balanceSubject && balances.value?.year == start.year
            && !balances.isLoading && balances.problem == nil
    }

    /// A confirmation includes the original selection and the two successful read tickets.
    var reviewStamp: ReviewStamp? {
        guard workdays != nil, hasCurrentBalances else { return nil }
        return ReviewStamp(selection: selection, quote: ticket, balances: balanceTicket)
    }

    /// Own leave retains a same-year refresh value as before. HR must not use a stale colleague preview.
    func balance(for type: UUID) -> LeaveBalance? {
        guard context.isCurrent(), balanced == balanceSubject,
              let value = balances.value, value.year == start.year,
              employeeID == nil || hasCurrentBalances else { return nil }
        return value.items.first { $0.typeID == type }
    }

    /// The balance of the chosen paid type, in the year the leave starts.
    public var balance: LeaveBalance? {
        guard let typeID else { return nil }
        return balance(for: typeID)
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
        let subject = balanceSubject
        let current = UUID()
        balanceTicket = current
        let fresh = balanced != subject || subject.employee != nil
        balanced = subject
        let problem = await balances.load(fresh: fresh) {
            let result = await balanceReader(subject.employee, subject.year)
            guard context.isCurrent(), !Task.isCancelled, balanceTicket == current,
                  balanceSubject == subject else { return .failure(APIProblem(.notAvailable)) }
            return result.flatMap { value in
                value.year == subject.year ? .success(value) : .failure(APIProblem(.unreachable))
            }
        }
        guard context.isCurrent(), !Task.isCancelled, balanceTicket == current,
              balanceSubject == subject else { return }
        context.noteEmployeeProblem(problem)
    }

    /// Waits for the person to stop changing dates, then asks. A newer question wins.
    public func loadQuote(debounce: Duration = .milliseconds(350)) async {
        invalidateQuote()
        guard context.isCurrent(), dateProblem == nil else { return }
        let current = ticket
        let subject = quoteSubject
        quoted = Counted(subject: subject, quote: .counting)
        if debounce > .zero {
            try? await Task.sleep(for: debounce)
        }
        guard context.isCurrent(), !Task.isCancelled, ticket == current, quoteSubject == subject else { return }
        let result = await count(subject.employee, subject.start, subject.end)
        guard context.isCurrent(), !Task.isCancelled, ticket == current, quoteSubject == subject else { return }
        switch result {
        case let .success(value) where value.startDate == subject.start.key && value.endDate == subject.end.key
            && value.workdays >= 0 && value.standardWeekendDays >= 0:
            quoted?.quote = .ready(value)
        case .success:
            quoted?.quote = .failed(APIProblem(.unreachable))
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
            quoted?.quote = .failed(problem)
        }
    }

    /// Asks again for the count and the balance, for when the server says they moved.
    func recount() async {
        let subject = quoteSubject
        invalidateQuote()
        invalidateBalances()
        await loadQuote(debounce: .zero)
        guard context.isCurrent(), quoteSubject == subject else { return }
        await loadBalances()
    }

    func retireDraft() {
        invalidateQuote()
        invalidateBalances()
        selectionChanged()
        reason = ""
        typeID = nil
    }

    /// Forgets the dates and the note.
    func restart() {
        reason = ""
        start = today.nextLikelyWorkday
        end = start
        invalidateQuote()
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
