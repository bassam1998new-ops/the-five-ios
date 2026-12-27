import CoreNetwork
import Foundation
import Observation

/// Leave that HR writes down for a colleague, from choosing the person to the server's receipt.
@MainActor
@Observable
final class RecordLeaveModel {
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
        draft = LeaveDraft(
            context: context, today: today, limits: nil,
            count: { employee, start, end in
                guard let employee else { return .failure(APIProblem(.invalid)) }
                return await context.managementAPI.teamLeaveWorkdays(
                    context.scope, employee: employee, start: start.key, end: end.key
                )
            },
            balances: { employee, year in
                await context.managementAPI.teamLeaveBalances(context.scope, year: year)
                    .map { $0.balances(of: employee) }
            }
        )
        write = SafeWrite { record, key in
            await context.managementAPI.recordLeave(context.scope, key: key, record)
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        write.retire()
        people = LiveLoad()
        types = LiveLoad()
        draft.employeeID = nil
        draft.typeID = nil
        draft.reason = ""
        draft.balances.retire()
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

    /// Nil until the form can be sent. More than is left needs a written reason.
    var record: TeamLeaveRecord? {
        guard context.isCurrent(), let employee = draft.employeeID, let type = draft.typeID, draft.dateProblem == nil,
              people.problem == nil, !people.isLoading, types.problem == nil, !types.isLoading,
              people.value?.recordable.contains(where: { $0.id == employee }) == true,
              types.value?.contains(where: { $0.id == type }) == true,
              let workdays = draft.workdays, workdays.workdays > 0, draft.reason.count <= LeaveDraft.reasonLimit
        else { return nil }
        let override = overrideNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.isOverBalance, override.isEmpty || override.count > LeaveDraft.reasonLimit {
            return nil
        }
        let note = draft.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return TeamLeaveRecord(
            employeeID: employee,
            leave: LeaveSubmission(
                typeID: type, startDate: draft.start.key, endDate: draft.end.key,
                reason: note.isEmpty ? nil : note, workdays: workdays.workdays, revision: workdays.revision
            ),
            overrideNote: draft.isOverBalance ? override : nil
        )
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

    func send() async {
        guard context.isCurrent(), let next = write.unconfirmedDraft ?? record else { return }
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
