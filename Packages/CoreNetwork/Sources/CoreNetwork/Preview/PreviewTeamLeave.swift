#if DEBUG
import Foundation

/// HR's side of leave: colleagues' balances and leave recorded for them.
enum PreviewTeamLeave {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        if let id = unapproved(call), let person = call.person {
            return undo(call, id, person, &state)
        }
        guard let pieces = call.pieces(after: "/v1/leave/team"), let person = call.person else { return nil }
        guard ["all", "team"].contains(reach("leaves", person, state)) else {
            return .refusal(403, "forbidden", "You do not have access to team leave.")
        }
        switch (call.method, pieces) {
        case ("GET", ["balances"]): return balances(call, person, &state)
        case ("GET", ["workdays"]): return PreviewLeave.preview(call, state)
        case ("GET", _) where pieces.first == "employees" && pieces.last == "requests" && pieces.count == 3:
            return history(call, pieces[1], &state)
        case ("POST", ["requests"]): return record(call, person, &state)
        default: return nil
        }
    }

    private static func unapproved(_ call: PreviewRequest) -> String? {
        guard call.method == "POST", let pieces = call.pieces(after: "/v1/leave/requests"), pieces.count == 2,
              pieces[1] == "unapprove"
        else { return nil }
        return pieces[0]
    }

    private static func undo(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard ["all", "team"].contains(reach("leaves", person, state)) else {
            return .refusal(403, "forbidden", "Only HR can withdraw this approval.")
        }
        let note = call.body["note"].text ?? ""
        guard (1 ... 1000).contains(note.utf16.count) else {
            return .refusal(400, "validation_error", "Write why the approval is withdrawn.")
        }
        // The request is in the person's own sample rows or in the team list's.
        for table in ["leave", PreviewApprovals.leaveTable] {
            var all = table == "leave" ? PreviewLeave.rows(&state) : PreviewApprovals.leaveRows(&state)
            guard let index = all.firstIndex(where: { $0["id"].text?.lowercased() == id.lowercased() }) else {
                continue
            }
            guard all[index]["status"] == "approved" else {
                return .refusal(409, "conflict", "This approval was already withdrawn or changed.")
            }
            guard canUndo(all[index]) else {
                return .refusal(409, "conflict", "This leave has already passed.")
            }
            all[index]["status"] = "rejected"
            all[index]["decisionNote"] = .string(note)
            all[index]["decidedAt"] = .string(PreviewClock.now)
            state.tables[table] = all
            return .success(["id": .string(id), "status": "rejected"])
        }
        return .refusal(404, "not_found", "This leave request was not found.")
    }

    static func canUndo(_ row: PreviewJSON) -> Bool {
        row["status"] == "approved" && (row["endDate"].text ?? "") >= PreviewClock.day(0)
    }

    private static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    private static let colleagues: [PreviewPerson] = [.lead, .employee, .owner]

    private static func rows(of employeeID: String, _ state: inout PreviewState) -> [PreviewJSON] {
        PreviewLeave.rows(&state).filter { $0["owner"].text == employeeID }
    }

    private static func balances(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        let records = reach("people", person, state) != "none"
        let year = call.query["year"] ?? String(PreviewClock.day(0).prefix(4))
        let employees: [PreviewJSON] = colleagues.compactMap { colleague in
            guard let id = colleague.employeeID else { return nil }
            return [
                "employeeId": .string(id), "employeeName": .string(colleague.name),
                "canRecord": .bool(records),
                "balances": .array(PreviewLeave.balanceRows(year, rows(of: id, &state))),
            ]
        }
        return .success(["year": .number(Double(Int(year) ?? 0)), "employees": .array(employees)])
    }

    /// Smaller than the server's page, so paging can be seen with the sample rows.
    static let historyPage = 3

    private static func history(_ call: PreviewRequest, _ id: String, _ state: inout PreviewState) -> PreviewReply {
        let offset = Int(call.query["offset"] ?? "0") ?? 0
        let theirs = rows(of: id, &state).sorted { ($0["createdAt"].text ?? "") > ($1["createdAt"].text ?? "") }
        let items: [PreviewJSON] = theirs.dropFirst(offset).prefix(historyPage).map { row in
            var item = PreviewLeave.item(row)
            item["employeeId"] = .string(id)
            item["canUndo"] = .bool(canUndo(row))
            return item
        }
        return .success(["items": .array(items), "hasMore": .bool(offset + historyPage < theirs.count)])
    }

    /// Only the owner and people who run People records may write leave down for somebody.
    private static func record(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard reach("people", person, state) != "none" else {
            return .refusal(403, "forbidden", "You cannot record leave for this person.")
        }
        let body = call.body
        guard let owner = colleagues.compactMap(\.employeeID).first(where: { $0 == body["employeeId"].text }) else {
            return .refusal(404, "not_found", "This employee is not available.")
        }
        let theirs = rows(of: owner, &state)
        if let refusal = PreviewLeave.refusal(body, theirs, state, who: "the employee has") {
            return refusal
        }
        var all = PreviewLeave.rows(&state)
        let id = PreviewClock.id(900 + all.count)
        all.insert([
            "id": .string(id), "owner": .string(owner), "leaveTypeId": body["leaveTypeId"],
            "startDate": body["startDate"], "endDate": body["endDate"], "workdays": body["workdays"],
            "status": "pending", "reason": body["reason"], "decisionNote": nil, "decidedAt": nil, "messages": [],
            "createdAt": .string(PreviewClock.now),
        ], at: 0)
        state.tables["leave"] = all
        return .success([
            "id": .string(id), "status": "pending", "workdays": body["workdays"], "payrollRevisionPeriods": [],
        ])
    }
}
#endif
