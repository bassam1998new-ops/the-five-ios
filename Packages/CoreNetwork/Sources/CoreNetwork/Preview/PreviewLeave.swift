#if DEBUG
import Foundation

/// Invented leave types and requests, with the refusals the server makes.
enum PreviewLeave {
    static let annual = PreviewClock.id(601)
    static let sick = PreviewClock.id(602)
    static let unpaid = PreviewClock.id(603)

    private struct Kind {
        let id: String
        let name: String
        let paid: Bool
        let days: Double
    }

    private struct Span {
        let start: Int
        let end: Int
        let days: Double
    }

    private static let types = [
        Kind(id: annual, name: "Annual", paid: true, days: 21),
        Kind(id: sick, name: "Sick", paid: true, days: 7),
        Kind(id: unpaid, name: "Unpaid", paid: false, days: 0),
    ]

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/leave"), let person = call.person else { return nil }
        guard (state.reachChanges[person]?["leaves"] ?? person.reaches["leaves"]) != "none" else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        switch (call.method, pieces.first, pieces.count) {
        case ("GET", "types", 1): return .success(["types": .array(types.map(typeRow))])
        case ("GET", "balances", 1): return balances(call, person, &state)
        case ("GET", "workdays", 1): return preview(call, state)
        case ("GET", "requests", 1): return list(call, person, &state)
        case ("POST", "requests", 1): return create(call, person, &state)
        case ("POST", "requests", 3) where pieces[2] == "cancel": return cancel(pieces[1], person, &state)
        case ("POST", "requests", 3) where pieces[2] == "reply": return reply(call, pieces[1], person, &state)
        default: return nil
        }
    }

    private static func typeRow(_ type: Kind) -> PreviewJSON {
        [
            "id": .string(type.id), "name": .string(type.name), "paid": .bool(type.paid),
            "daysPerYear": .number(type.days), "color": nil,
        ]
    }

    // MARK: Rows

    static func rows(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("leave") {
            var rows: [PreviewJSON] = []
            var number = 700
            for person in PreviewPerson.allCases {
                guard let owner = person.employeeID else { continue }
                rows.append(row(number, owner, annual, Span(start: 20, end: 22, days: 3), "pending"))
                rows.append(row(number + 1, owner, annual, Span(start: -40, end: -38, days: 3), "approved"))
                let past = Span(start: -70, end: -70, days: 1)
                rows.append(row(number + 2, owner, sick, past, "rejected", note: "Sample decision note."))
                var asked = row(number + 3, owner, unpaid, Span(start: 45, end: 45, days: 1), "more_info")
                asked["messages"] = [PreviewApprovalsSeed.message("question", "Is this for a family visit?", -1)]
                rows.append(asked)
                if person == .lead {
                    // One approval still ahead, for HR to take back.
                    rows.append(row(number + 4, owner, annual, Span(start: 60, end: 61, days: 2), "approved"))
                }
                number += 10
            }
            return rows
        }
    }

    private static func row(
        _ number: Int, _ owner: String, _ type: String, _ span: Span,
        _ status: String, note: String? = nil
    ) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "owner": .string(owner), "leaveTypeId": .string(type),
            "startDate": .string(PreviewClock.day(span.start)), "endDate": .string(PreviewClock.day(span.end)),
            "workdays": .number(span.days), "status": .string(status), "reason": "Sample reason.",
            "decisionNote": note.map(PreviewJSON.string) ?? .null,
            "decidedAt": status == "pending" ? nil : .string(PreviewClock.instant(span.start - 10)),
            "createdAt": .string(PreviewClock.instant(min(span.start, 0) - 12)), "messages": [],
        ]
    }

    static func item(_ row: PreviewJSON) -> PreviewJSON {
        var item = row
        item["employeeId"] = .null
        item["employeeName"] = .null
        item["leaveTypeName"] = types.first { $0.id == row["leaveTypeId"].text }.map { .string($0.name) } ?? .null
        item["canDecide"] = false
        item["canUndo"] = false
        if case var .object(fields) = item {
            fields["owner"] = nil
            item = .object(fields)
        }
        return item
    }

    private static func mine(_ person: PreviewPerson, _ state: inout PreviewState) -> [PreviewJSON] {
        rows(&state).filter { $0["owner"].text == person.employeeID }
    }

    private static func list(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard call.query["scope"] == "me" else { return .refusal(403, "forbidden", "You do not have access to this.") }
        let status = call.query["status"] ?? "all"
        let items = mine(person, &state).filter { status == "all" || $0["status"].text == status }
        return .success(["items": .array(items.map(item))])
    }

    // MARK: Balances

    private static func remaining(_ type: Kind, _ year: String, _ rows: [PreviewJSON]) -> (Double, Double) {
        let counted = rows.filter {
            $0["leaveTypeId"].text == type.id && $0["startDate"].text?.hasPrefix(year) == true
        }
        func total(_ statuses: Set<String>) -> Double {
            counted.filter { statuses.contains($0["status"].text ?? "") }
                .reduce(0) { $0 + ($1["workdays"].double ?? 0) }
        }
        return (total(["approved"]), total(["pending", "more_info"]))
    }

    private static func balances(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        let year = call.query["year"] ?? String(PreviewClock.day(0).prefix(4))
        guard let number = Int(year), year.count == 4, year.hasPrefix("20") else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        let balances = balanceRows(year, mine(person, &state))
        return .success(["year": .number(Double(number)), "balances": .array(balances)])
    }

    /// What one person has left of each paid type, from their rows.
    static func balanceRows(_ year: String, _ rows: [PreviewJSON]) -> [PreviewJSON] {
        types.filter(\.paid).map { type in
            let (used, pending) = remaining(type, year, rows)
            return [
                "leaveTypeId": .string(type.id), "leaveTypeName": .string(type.name),
                "allowance": .number(type.days), "used": .number(used), "pending": .number(pending),
                "remaining": .number(type.days - used - pending),
            ]
        }
    }

    // MARK: Workdays

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private static func date(_ text: String?) -> Date? {
        let parts = (text ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, ServerDate.isDay(text ?? "") else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func span(_ start: Date, _ end: Date) -> Int {
        (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
    }

    /// Friday and Saturday are the weekend. A changed schedule also drops Thursdays.
    private static func count(_ start: Date, _ end: Date, _ state: PreviewState) -> Int {
        let weekend: Set = state.tables["leaveSchedule"] == nil ? [6, 7] : [5, 6, 7]
        return (0 ..< max(span(start, end), 0)).count { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return false }
            return !weekend.contains(calendar.component(.weekday, from: day))
        }
    }

    private static func revision(_ state: PreviewState) -> String {
        "sample-\(state.tables["leaveSchedule"]?.count ?? 0)"
    }

    static func preview(_ call: PreviewRequest, _ state: PreviewState) -> PreviewReply {
        guard let start = date(call.query["startDate"]), let end = date(call.query["endDate"]), end >= start else {
            return .refusal(400, "validation_error", "Choose a start and an end date.")
        }
        return .success([
            "startDate": .string(call.query["startDate"] ?? ""), "endDate": .string(call.query["endDate"] ?? ""),
            "workdays": .number(Double(count(start, end, state))), "revision": .string(revision(state)),
            "standardWeekendDays": 0,
        ])
    }

    // MARK: Writes

    private static func create(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard let owner = person.employeeID else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        let body = call.body
        if let refusal = refusal(body, mine(person, &state), state, who: "you have") {
            return refusal
        }
        var all = rows(&state)
        let number = 900 + all.count
        all.insert([
            "id": .string(PreviewClock.id(number)), "owner": .string(owner), "leaveTypeId": body["leaveTypeId"],
            "startDate": body["startDate"], "endDate": body["endDate"], "workdays": body["workdays"],
            "status": "pending", "reason": body["reason"], "decisionNote": nil, "decidedAt": nil, "messages": [],
            "createdAt": .string(PreviewClock.now),
        ], at: 0)
        state.tables["leave"] = all
        return .success(["id": .string(PreviewClock.id(number)), "status": "pending", "workdays": body["workdays"]])
    }

    /// The refusals for a new request, against the rows of the person it is for. A reason for going
    /// over the balance lifts that one refusal.
    static func refusal(
        _ body: PreviewJSON, _ rows: [PreviewJSON], _ state: PreviewState, who: String
    ) -> PreviewReply? {
        func invalid(_ message: String) -> PreviewReply {
            .refusal(400, "validation_error", message)
        }
        func conflict(_ message: String) -> PreviewReply {
            .refusal(409, "conflict", message)
        }
        guard let start = date(body["startDate"].text), let end = date(body["endDate"].text), end >= start else {
            return invalid("Choose a start and an end date.")
        }
        guard let type = types.first(where: { $0.id == body["leaveTypeId"].text }) else {
            return invalid("Choose a leave type.")
        }
        if (body["reason"].text?.count ?? 0) > 1000 {
            return invalid("Keep the note to 1000 characters.")
        }
        if span(start, end) > 90 {
            return invalid("Ask for at most 90 days in one request.")
        }
        let days = Double(count(start, end, state))
        if body["revision"].text != revision(state) || body["workdays"].double != days {
            return conflict("The work schedule changed. Check the count again before sending.")
        }
        if days == 0 {
            return invalid("Choose valid dates with at least one working day in your schedule.")
        }
        let overlaps = rows.contains { row in
            guard ["pending", "more_info", "approved"].contains(row["status"].text ?? ""),
                  let from = date(row["startDate"].text), let to = date(row["endDate"].text)
            else { return false }
            return from <= end && to >= start
        }
        if overlaps {
            return conflict("There is already leave on these dates.")
        }
        let (used, pending) = remaining(type, String((body["startDate"].text ?? "").prefix(4)), rows)
        if type.paid, days > type.days - used - pending, body["overrideBalance"] != true {
            return conflict(
                "This is more than \(who) left of this type this year, counting requests still waiting."
            )
        }
        return nil
    }

    private static func cancel(
        _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        var all = rows(&state)
        guard let index = all.firstIndex(where: {
            $0["id"].text?.lowercased() == id && $0["owner"].text == person.employeeID
        }) else { return .refusal(404, "not_found", "This leave request was not found.") }
        guard ["pending", "more_info"].contains(all[index]["status"].text ?? "") else {
            return .refusal(409, "conflict", "This request is no longer open.")
        }
        all[index]["status"] = "cancelled"
        all[index]["decidedAt"] = .string(PreviewClock.now)
        state.tables["leave"] = all
        return .success(["id": .string(id), "status": "cancelled"])
    }
}

extension PreviewLeave {
    /// The employee's answer: the same request waits for a decision again.
    private static func reply(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        var all = rows(&state)
        guard let index = all.firstIndex(where: {
            $0["id"].text?.lowercased() == id && $0["owner"].text == person.employeeID
        }) else { return .refusal(404, "not_found", "This leave request was not found.") }
        guard all[index]["status"] == "more_info" else {
            return .refusal(409, "conflict", "This request is not waiting for an answer.")
        }
        let text = call.body["message"].text ?? ""
        guard (1 ... LeaveMessage.limit).contains(text.utf16.count) else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        let message = PreviewApprovalsSeed.message("reply", text, 0)
        all[index]["messages"] = .array(all[index]["messages"].items + [message])
        all[index]["status"] = "pending"
        state.tables["leave"] = all
        return .success(["id": .string(id), "status": "pending"])
    }
}
#endif
