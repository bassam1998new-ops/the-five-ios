import CoreNetwork
import Foundation
import Observation

/// Leave that HR writes down for a colleague, from choosing the person to the server's receipt.
@MainActor
@Observable
final class RecordLeaveModel {
    struct Review: Equatable {
        let record: TeamLeaveRecord
        let stamp: LeaveDraft.ReviewStamp
        let name: String
    }

    let context: HRFeatureContext
    let draft: LeaveDraft
    private(set) var people = LiveLoad<TeamLeaveBalances>()
    private(set) var types = LiveLoad<[LeaveType]>()
    let write: SafeWrite<TeamLeaveRecord, RecordedLeave>
    var overrideNote = ""
    /// The server refused because the schedule changed; the new count must be confirmed again.
    private(set) var scheduleChanged = false

    init(context: HRFeatureContext, today: LeaveDay = .today()) {
        self.context = context
        let draft = LeaveDraft(
            context: context, today: today, limits: nil,
            count: { employee, start, end in
                guard let employee else { return .failure(APIProblem(.invalid)) }
                return await context.managementAPI.teamLeaveWorkdays(
                    context.scope, employee: employee, start: start.key, end: end.key
                )
            },
            balances: { employee, year in
                guard let employee else { return .failure(APIProblem(.invalid)) }
                return await context.managementAPI.teamLeaveBalances(context.scope, year: year)
                    .flatMap { team in
                        guard let balance = team.recordableBalances(of: employee) else {
                            return .failure(APIProblem(.notAvailable))
                        }
                        return .success(balance)
                    }
            }
        )
        self.draft = draft
        write = SafeWrite { record, key in
            await context.managementAPI.recordLeave(context.scope, key: key, record) {
                context.isCurrent() && draft.employeeID == record.employeeID
                    && draft.typeID == record.leave.typeID && draft.start.key == record.leave.startDate
                    && draft.end.key == record.leave.endDate
            }
        }
        draft.onSelectionChanged = { [weak self] in
            self?.overrideNote = ""
            self?.clearRefusal()
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        write.retire()
        people = LiveLoad()
        types = LiveLoad()
        draft.employeeID = nil
        draft.retireDraft()
        overrideNote = ""
        scheduleChanged = false
    }

    var receipt: RecordedLeave? {
        if case let .confirmed(receipt) = write.phase {
            return receipt
        }
        return nil
    }

    /// Nothing may be edited while a send is running or its fate is unknown.
    var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    private var selectedType: LeaveType? {
        types.value?.first { $0.id == draft.typeID }
    }

    var balanceProblem: APIProblem? {
        if let problem = draft.balances.problem { return problem }
        if draft.hasCurrentBalances, selectedType?.paid == true, draft.balance == nil {
            return APIProblem(.unreachable)
        }
        return nil
    }

    var isOverBalance: Bool {
        selectedType?.paid == true && draft.hasCurrentBalances && draft.isOverBalance
    }

    /// Nil until the exact current workday quote and eligible colleague's balance are known.
    /// Paid types require a matching balance; unpaid types legitimately have no balance line.
    var record: TeamLeaveRecord? {
        guard context.isCurrent(), let employee = draft.employeeID, let type = selectedType, draft.dateProblem == nil,
              people.problem == nil, !people.isLoading, types.problem == nil, !types.isLoading,
              people.value?.recordable.contains(where: { $0.id == employee }) == true,
              draft.hasCurrentBalances, !type.paid || draft.balance != nil,
              let workdays = draft.workdays, workdays.workdays > 0, draft.reason.count <= LeaveDraft.reasonLimit
        else { return nil }
        let override = overrideNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if isOverBalance, override.isEmpty || override.count > LeaveDraft.reasonLimit {
            return nil
        }
        let note = draft.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return TeamLeaveRecord(
            employeeID: employee,
            leave: LeaveSubmission(
                typeID: type.id, startDate: draft.start.key, endDate: draft.end.key,
                reason: note.isEmpty ? nil : note, workdays: workdays.workdays, revision: workdays.revision
            ),
            overrideNote: isOverBalance ? override : nil
        )
    }

    var review: Review? {
        guard let record, let stamp = draft.reviewStamp else { return nil }
        return Review(record: record, stamp: stamp, name: personName)
    }

    var personName: String {
        people.value?.people.first { $0.id == draft.employeeID }?.name ?? ""
    }

    func load() async {
        guard context.isCurrent() else { return }
        await context.reportManagementProblem(
            people.load { await context.managementAPI.teamLeaveBalances(context.scope, year: draft.today.year) }
        )
        await context.reportManagementProblem(types.load { await context.managementAPI.leaveTypes(context.scope) })
        guard context.isCurrent() else { return }
        draft.chooseDefaultType(types.value ?? [])
    }

    func send(reviewed: Review? = nil) async {
        guard context.isCurrent(), let next = write.unconfirmedDraft ?? record else { return }
        if let reviewed {
            guard write.unconfirmedDraft == nil, review == reviewed else { return }
        }
        scheduleChanged = false
        await write.send(next)
        guard case let .refused(problem) = write.phase else { return }
        context.reportManagementProblem(problem)
        guard problem.kind == .conflict else { return }
        await draft.recount()
        if let workdays = draft.workdays {
            scheduleChanged = workdays.revision != next.leave.revision || workdays.workdays != next.leave.workdays
        }
    }

    /// Changing anything the person typed clears an earlier refusal.
    func clearRefusal() {
        write.clear()
        scheduleChanged = false
    }
}
