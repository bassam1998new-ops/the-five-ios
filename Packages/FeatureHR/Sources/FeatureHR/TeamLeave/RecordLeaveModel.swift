import CoreNetwork
import Foundation
import Observation

/// Leave that HR writes down for a colleague, from choosing the person to the server's receipt.
@MainActor
@Observable
final class RecordLeaveModel {
    let context: HRFeatureContext
    let draft: LeaveDraft
    let people = LiveLoad<TeamLeaveBalances>()
    let types = LiveLoad<[LeaveType]>()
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
                return await context.api.teamLeaveWorkdays(
                    context.scope, employee: employee, start: start.key, end: end.key
                )
            },
            balances: { employee, year in
                await context.api.teamLeaveBalances(context.scope, year: year).map { $0.balances(of: employee) }
            }
        )
        write = SafeWrite { record, key in
            await context.api.recordLeave(context.scope, key: key, record)
        }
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
        guard let employee = draft.employeeID, let type = draft.typeID, draft.dateProblem == nil,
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
        await context.noteEmployeeProblem(
            people.load { await context.api.teamLeaveBalances(context.scope, year: draft.today.year) }
        )
        await context.noteEmployeeProblem(types.load { await context.api.leaveTypes(context.scope) })
        draft.chooseDefaultType(types.value ?? [])
    }

    func send() async {
        guard let next = write.unconfirmedDraft ?? record else { return }
        scheduleChanged = false
        await write.send(next)
        guard case let .refused(problem) = write.phase else { return }
        context.noteEmployeeProblem(problem)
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
