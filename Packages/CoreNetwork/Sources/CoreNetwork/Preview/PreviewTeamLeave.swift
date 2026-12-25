#if DEBUG
import Foundation

/// HR's side of leave: colleagues' balances and leave recorded for them.
enum PreviewTeamLeave {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/leave/team"), let person = call.person else { return nil }
        guard ["all", "team"].contains(reach("leaves", person, state)) else {
            return .refusal(403, "forbidden", "You do not have access to team leave.")
        }
        switch (call.method, pieces) {
        case ("GET", ["balances"]): return balances(call, &state)
        case ("GET", ["workdays"]): return PreviewLeave.preview(call, state)
        case ("POST", ["requests"]): return record(call, person, &state)
        default: return nil
        }
    }

    private static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    private static let colleagues: [PreviewPerson] = [.lead, .employee, .owner]

    private static func rows(of employeeID: String, _ state: inout PreviewState) -> [PreviewJSON] {
        PreviewLeave.rows(&state).filter { $0["owner"].text == employeeID }
    }

    private static func balances(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        let year = call.query["year"] ?? String(PreviewClock.day(0).prefix(4))
        let employees: [PreviewJSON] = colleagues.compactMap { colleague in
            guard let id = colleague.employeeID else { return nil }
            return [
                "employeeId": .string(id), "employeeName": .string(colleague.name),
                "balances": .array(PreviewLeave.balanceRows(year, rows(of: id, &state))),
            ]
        }
        return .success(["year": .number(Double(Int(year) ?? 0)), "employees": .array(employees)])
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
