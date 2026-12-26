#if DEBUG
import Foundation

/// Synthetic management replies against the same item/request tables the employee reads.
enum PreviewPayslipQuestions {
    struct Record {
        let person: PreviewPerson
        let item: PreviewJSON
        var thread: PreviewJSON
    }

    static func canManage(_ person: PreviewPerson, _ state: PreviewState) -> Bool {
        // Not production authorization. Only the sample full-payroll grant is used.
        (state.reachChanges[person]?["payroll"] ?? person.reaches["payroll"]) == "all"
    }

    static func handle(
        _ call: PreviewRequest, pieces: [String], person: PreviewPerson, state: inout PreviewState
    ) -> PreviewReply {
        let allowed = canManage(person, state)
        let records = allowed ? visible(to: person, state: state) : []
        if call.method == "GET", pieces.isEmpty {
            return .success(["questions": .array(records.filter { $0.thread["status"] == "pending" }.map(summary))])
        }
        guard let id = pieces.first, let record = records.first(where: { $0.thread["requestId"].text == id }) else {
            return .refusal(404, "not_found", "This sample question was not found.")
        }
        if call.method == "GET", pieces.count == 1 {
            return .success(detail(record))
        }
        guard call.method == "POST", pieces.count == 2, pieces.last == "answer" else {
            return .refusal(404, "not_found")
        }
        return answer(call, record: record, state: &state)
    }

    private static func visible(to person: PreviewPerson, state: PreviewState) -> [Record] {
        PreviewPerson.allCases.filter { $0 != person && $0.employeeID != nil }.flatMap { other in
            PreviewPayslips.payslips(other).compactMap { item -> Record? in
                guard let id = item["id"].text,
                      let thread = state.tables[PreviewPayslips.problemTable(id)]?.first,
                      thread["requestId"] != .null
                else { return nil }
                return Record(person: other, item: item, thread: thread)
            }
        }
    }

    private static func summary(_ record: Record) -> PreviewJSON {
        [
            "requestId": record.thread["requestId"], "employeeName": record.item["employeeName"],
            "period": record.item["period"], "category": record.thread["category"],
            "askedAt": record.thread["messages"].items.first?["at"] ?? .string(PreviewClock.now),
            "canReply": true,
        ]
    }

    private static func detail(_ record: Record) -> PreviewJSON {
        let canReply = record.thread["status"] == "pending"
        return [
            "requestId": record.thread["requestId"], "employeeName": record.item["employeeName"],
            "period": record.item["period"], "category": record.thread["category"], "status": record.thread["status"],
            "canReply": .bool(canReply), "role": nil, "code": nil, "superseded": false,
            "currency": record.item["currency"], "gross": record.item["totalEarnings"], "net": record.item["net"],
            "totalDeductions": record.item["totalDeductions"], "messages": record.thread["messages"],
            "earnings": canReply ? record.item["earnings"] : [],
            "deductions": canReply ? record.item["deductions"] : [],
        ]
    }

    private static func answer(_ call: PreviewRequest, record: Record, state: inout PreviewState) -> PreviewReply {
        guard let action = call.body["action"].text, ["reply", "resolve"].contains(action),
              let message = call.body["message"].text?.trimmingCharacters(in: .whitespacesAndNewlines),
              (1 ... PayslipQuestionAnswer.limit).contains(message.utf16.count),
              let key = call.key, UUID(uuidString: key) != nil, let item = record.item["id"].text
        else { return .refusal(400, "validation_error", "Write an answer.") }
        guard record.thread["status"] == "pending" else {
            return .refusal(409, "conflict", "This sample question is closed.")
        }
        var thread = record.thread
        thread["messages"] = .array(thread["messages"].items + [PreviewPayslips.message(action, message, 0, id: key)])
        thread["status"] = action == "resolve" ? "done" : "pending"
        state.tables[PreviewPayslips.problemTable(item)] = [thread]
        PreviewNotifications.append(
            to: record.person, title: "Sample payslip answer", link: "/payslips-mine/help/\(item)", state: &state
        )
        return .success(["requestId": thread["requestId"]])
    }
}
#endif
