#if DEBUG
import Foundation

/// Team leave, the approvals inbox and the home figures, with the server's refusals.
enum PreviewApprovals {
    static let leaveTable = "approvals.leave"
    static let correctionTable = "approvals.corrections"

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person else { return nil }
        if call.method == "GET", call.path == "/v1/approvals" {
            return inbox(person, &state)
        }
        if call.method == "GET", call.path == "/v1/leave/requests", call.query["scope"] == "team" {
            return teamLeave(call, person, &state)
        }
        if call.method == "GET", call.path == "/v1/home", state.features.contains("home") {
            return .success(home(person, state))
        }
        if call.method == "GET", let reply = proof(call, person, &state) {
            return reply
        }
        if call.method == "POST", let reply = question(call, person, &state) {
            return reply
        }
        let pieces = call.pieces(after: "/v1/approvals") ?? []
        guard call.method == "POST", pieces.count == 3, pieces[2] == "decision" else { return nil }
        let table = pieces[0] == "leave" ? leaveTable : correctionTable
        return decide(call, person, table: table, id: pieces[1], &state)
    }

    private static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    private static func seesLeave(_ person: PreviewPerson, _ state: PreviewState) -> Bool {
        ["all", "team"].contains(reach("leaves", person, state))
    }

    /// Never the person's own row. A team reach stops at the rows marked as their team.
    static func visible(_ row: PreviewJSON, _ person: PreviewPerson, _ state: PreviewState) -> Bool {
        if let own = person.employeeID, row["employeeId"].text == own {
            return false
        }
        if row["leaveTypeId"] == .null {
            return reach("fingerprint", person, state) == "all"
        }
        switch reach("leaves", person, state) {
        case "all": return true
        case "team": return row["team"] == true
        default: return false
        }
    }

    static func leaveRows(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows(leaveTable, seed: PreviewApprovalsSeed.leave)
    }

    static func correctionRows(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows(correctionTable, seed: PreviewApprovalsSeed.corrections)
    }

    private static func shown(_ row: PreviewJSON) -> PreviewJSON {
        guard case var .object(fields) = row else { return row }
        for key in ["team", "balanceShort", "periods"] {
            fields[key] = nil
        }
        if row["leaveTypeId"] == .null {
            fields["status"] = nil
        } else {
            fields["canDecide"] = .bool(row["status"] == "pending")
            fields["canUndo"] = .bool(PreviewTeamLeave.canUndo(row))
        }
        return .object(fields)
    }

    private static func inbox(_ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        guard seesLeave(person, state) || reach("fingerprint", person, state) == "all" else {
            return .refusal(403, "forbidden", "You do not have access to requests.")
        }
        let now = state
        let leave = leaveRows(&state).filter { $0["status"] == "pending" && visible($0, person, now) }
        let corrections = correctionRows(&state).filter { $0["status"] == "pending" && visible($0, person, now) }
        let items = leave.map { ["kind": "leave", "request": shown($0)] as PreviewJSON }
            + corrections.map { ["kind": "attendance", "request": shown($0)] as PreviewJSON }
        return .success([
            "items": .array(items),
            "counts": [
                "total": .number(Double(items.count)), "leave": .number(Double(leave.count)),
                "attendance": .number(Double(corrections.count)),
            ],
        ])
    }

    private static func teamLeave(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard seesLeave(person, state) else {
            return .refusal(403, "forbidden", "You do not have access to team leave.")
        }
        let status = call.query["status"] ?? "all"
        let now = state
        let rows = leaveRows(&state).filter {
            (status == "all" || $0["status"].text == status) && visible($0, person, now)
        }
        return .success(["items": .array(rows.map(shown))])
    }

    private static func decide(
        _ call: PreviewRequest, _ person: PreviewPerson, table: String, id: String, _ state: inout PreviewState
    ) -> PreviewReply {
        let isLeave = table == leaveTable
        var rows = isLeave ? leaveRows(&state) : correctionRows(&state)
        guard let index = rows.firstIndex(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "This request was not found.")
        }
        let row = rows[index]
        if let own = person.employeeID, row["employeeId"].text == own {
            return .refusal(403, "forbidden", "You cannot decide your own request.")
        }
        guard visible(row, person, state) else {
            return .refusal(404, "not_found", "This request was not found.")
        }
        let decision = call.body["decision"].text
        let note = call.body["note"].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard decision == "approve" || decision == "reject", note.utf16.count <= (isLeave ? 1000 : 500) else {
            return .refusal(400, "validation_error", "Check the decision and the note.")
        }
        if decision == "reject", note.isEmpty {
            return .refusal(400, "validation_error", "Write a reason for the rejection.")
        }
        guard row["status"] == "pending" else {
            return .refusal(409, "conflict", "This request was already decided.")
        }
        if decision == "approve", row["needsWitness"] == true {
            return .refusal(409, "conflict", "The employee must show HR their code in person.")
        }
        if decision == "approve", row["balanceShort"] == true {
            return .refusal(409, "conflict", "The employee does not have enough days left for this leave.")
        }
        let status: PreviewJSON = decision == "approve" ? "approved" : "rejected"
        rows[index]["status"] = status
        rows[index]["decisionNote"] = note.isEmpty ? .null : .string(note)
        state.tables[table] = rows
        var data: PreviewJSON = ["id": .string(id), "status": status, "kind": isLeave ? "leave" : "attendance"]
        if isLeave {
            data["payrollRevisionPeriods"] = decision == "approve" ? .array(row["periods"].items) : []
        }
        return .success(data)
    }

    /// HR's question on a waiting leave request or correction.
    private static func question(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply? {
        let leave = call.pieces(after: "/v1/leave/requests")
        guard let pieces = leave ?? call.pieces(after: "/v1/attendance/corrections"),
              pieces.count == 2, pieces[1] == "question"
        else { return nil }
        let isLeave = leave != nil
        let table = isLeave ? leaveTable : correctionTable
        var rows = isLeave ? leaveRows(&state) : correctionRows(&state)
        guard let index = rows.firstIndex(where: { $0["id"].text == pieces[0] }), visible(rows[index], person, state)
        else { return .refusal(404, "not_found", "This request was not found.") }
        guard rows[index]["status"] == "pending" else {
            return .refusal(409, "conflict", "This request was already decided.")
        }
        if isLeave {
            let text = call.body["message"].text ?? ""
            guard (1 ... LeaveMessage.limit).contains(text.utf16.count) else {
                return .refusal(400, "validation_error", "The request is not valid.")
            }
            let message = PreviewApprovalsSeed.message("question", text, 0)
            rows[index]["messages"] = .array(rows[index]["messages"].items + [message])
            rows[index]["status"] = "more_info"
        } else {
            let note = call.body["note"].text ?? ""
            let proof = call.body["proof"].items.compactMap(\.text)
            guard EvidenceRequest.noteLength.contains(note.utf16.count), !proof.isEmpty else {
                return .refusal(400, "validation_error", "Write 10 to 500 characters and choose what to ask for.")
            }
            rows[index]["question"] = .string(note)
            rows[index]["evidenceRequest"] = PreviewAttendance.request(note, proof)
        }
        state.tables[table] = rows
        return .success(["id": .string(pieces[0]), "status": isLeave ? "more_info" : "open"])
    }

    /// Only the sample employee has punched today: by the sample record, or by checking in here.
    static func today(_ person: PreviewPerson, _ state: PreviewState) -> PreviewJSON {
        let counted = state.tables["checkin", default: []].filter {
            ["saved", "approved", "accepted"].contains($0["status"].text)
        }
        guard person == .employee, state.features.contains("attendance") || !counted.isEmpty else { return nil }
        let out = counted.contains { $0["body"]["kind"] == "out" }
        return [
            "status": "late", "checkedInAt": .string(PreviewClock.instant(0)),
            "checkedOutAt": out ? .string(PreviewClock.instant(0)) : nil,
        ]
    }

    private static func home(_ person: PreviewPerson, _ state: PreviewState) -> PreviewJSON {
        let activity: PreviewJSON = [
            "id": "sample-activity", "title": "Sample leave was requested", "category": "leave",
            "occurredAt": .string(PreviewClock.instant(-1)),
        ]
        var figures: [String: PreviewJSON] = [
            "todayAttendance": today(person, state),
            "unreadNotificationsCount": 2,
            "recentActivity": [activity],
            "viewer": [
                "userId": .string(person.userID), "orgId": .string(PreviewAccounts.organizationID),
                "orgName": "Sample Company", "role": nil, "fullName": .string(person.name),
                "employeeId": person.employeeID.map(PreviewJSON.string) ?? .null,
            ],
        ]
        if let overview = PreviewManagementHome.overview(person, state) {
            figures["managementOverview"] = overview
            let queues = overview["mobileApprovals"]
            let counts = [queues["leave"], queues["attendanceCorrection"]]
            figures["pendingApprovalsCount"] = counts
                .allSatisfy { $0["state"] == "loaded" || $0["state"] == "not_admitted" }
                ? .number(counts.compactMap { $0["count"].double }.reduce(0, +)) : nil
        }
        // As the server: only whoever may open everyone's attendance has a week, and an approved
        // correction inside it leaves no honest number.
        if reach("fingerprint", person, state) == "all" {
            if correctedThisWeek(state) {
                figures["weekNotCounted"] = true
            } else {
                figures["weekSummary"] = ["daysPresent": 4, "daysLate": 1]
            }
        }
        return .object(figures)
    }

    private static func correctedThisWeek(_ state: PreviewState) -> Bool {
        var copy = state
        let today = PreviewClock.day(0)
        let sevenDaysAgo = PreviewClock.day(-6)
        return correctionRows(&copy).contains { row in
            let date = row["date"].text ?? ""
            return row["status"] == "approved" && date >= sevenDaysAgo && date <= today
        }
    }
}
#endif
