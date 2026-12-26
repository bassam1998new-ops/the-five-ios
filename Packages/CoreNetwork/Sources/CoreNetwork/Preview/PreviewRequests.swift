#if DEBUG
import Foundation

/// Requests to People HR: changes to a person's details, transport and accommodation. A person lists
/// their own; People HR, here anyone whose people reach is everyone, lists and answers all of them.
enum PreviewRequests {
    private static let details = "requests.details"
    private static let services = "requests.services"
    /// Kept on each row to know whose it is, and never sent.
    private static let owner = "owner"

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person, let pieces = call.pieces(after: "/v1/requests"), let area = pieces.first
        else { return nil }
        let table = area == "details" ? details : services
        var rows = state.rows(table) { area == "details" ? detailsSeed() : servicesSeed() }
        defer { state.tables[table] = rows }
        let isPeopleHR = PreviewWork.reach("people", person, state) == "all"
        switch (call.method, pieces.count) {
        case ("GET", 1):
            guard person.employeeID != nil else { return notLinked }
            return list(rows.filter { $0[owner].text == person.rawValue }, person)
        case ("GET", 2) where pieces[1] == "waiting":
            return isPeopleHR ? list(rows, person, deciding: true) : PreviewWork.forbidden
        case ("POST", 1):
            guard person.employeeID != nil else { return notLinked }
            let id = PreviewWork.newID(8600, &state)
            return area == "details"
                ? addDetails(call, person, id, &rows)
                : addService(call, person, id, &rows, state)
        case ("GET", 3) where pieces[2] == "proof":
            return proof(pieces[1], person, isPeopleHR, rows)
        case ("POST", 3):
            guard let index = rows.firstIndex(where: { $0["id"].text == pieces[1] }) else {
                return PreviewWork.missing
            }
            if pieces[2] == "cancel" {
                return cancel(&rows[index], person)
            }
            guard pieces[2] == "decision" else { return nil }
            guard isPeopleHR else { return PreviewWork.forbidden }
            return decide(call, person.rawValue, &rows[index])
        default:
            return nil
        }
    }

    private static var notLinked: PreviewReply {
        .refusal(404, "not_found", "No employee record is linked to this account.")
    }

    private static func list(_ rows: [PreviewJSON], _ person: PreviewPerson, deciding: Bool = false) -> PreviewReply {
        let shown = rows.map { row -> PreviewJSON in
            guard case var .object(fields) = row else { return row }
            let isMine = row[owner].text == person.rawValue
            let isPending = row["status"] == "pending"
            fields[owner] = nil
            fields["canCancel"] = .bool(isMine && isPending)
            fields["canDecide"] = .bool(deciding && !isMine && isPending && row["field"] != "bank_account")
            return .object(fields)
        }
        return .success(["requests": .array(shown)])
    }

    private static func cancel(_ row: inout PreviewJSON, _ person: PreviewPerson) -> PreviewReply {
        guard row[owner].text == person.rawValue else { return PreviewWork.missing }
        guard row["status"] == "pending" else { return answered }
        row["status"] = "cancelled"
        return .success(["id": row["id"]])
    }

    private static var answered: PreviewReply {
        .refusal(409, "conflict", "That request was already answered.")
    }

    private static func decide(_ call: PreviewRequest, _ asker: String, _ row: inout PreviewJSON) -> PreviewReply {
        guard row[owner].text != asker else {
            return .refusal(403, "forbidden", "Someone else needs to answer a request about your own record.")
        }
        guard row["status"] == "pending" else { return answered }
        guard let decision = call.body["decision"].text else { return PreviewWork.invalid }
        row["status"] = .string(decision)
        row["note"] = call.body.has("note") ? call.body["note"] : nil
        row["decidedAt"] = .string(PreviewClock.instant(0))
        return .success(["id": row["id"]])
    }

    private static func proof(
        _ id: String, _ person: PreviewPerson, _ isPeopleHR: Bool, _ rows: [PreviewJSON]
    ) -> PreviewReply {
        guard let row = rows.first(where: { $0["id"].text == id }),
              isPeopleHR || row[owner].text == person.rawValue
        else { return PreviewWork.missing }
        return .success([
            "url": .string(PreviewDocuments.storageHost + "proof/receipt.pdf?token=sample"), "expiresInSeconds": 600,
        ])
    }

    private static func addDetails(
        _ call: PreviewRequest, _ person: PreviewPerson, _ id: PreviewJSON, _ rows: inout [PreviewJSON]
    ) -> PreviewReply {
        guard PreviewWork.length(call.body["value"], 1 ... 500), let field = call.body["field"].text else {
            return PreviewWork.invalid
        }
        guard !rows.contains(where: {
            $0[owner].text == person.rawValue && $0["status"] == "pending" && $0["field"].text == field
        }) else {
            return .refusal(409, "conflict", "A request for this is already waiting.")
        }
        var row = detailsRow(id, field, call.body["value"])
        row[owner] = .string(person.rawValue)
        row["employeeName"] = .string(person.name)
        row["reason"] = call.body.has("reason") ? call.body["reason"] : nil
        rows.insert(row, at: 0)
        return .success(["id": id])
    }

    private static func addService(
        _ call: PreviewRequest, _ person: PreviewPerson, _ id: PreviewJSON, _ rows: inout [PreviewJSON],
        _ state: PreviewState
    ) -> PreviewReply {
        let body = call.body
        let isTrip = body["kind"] == "transportation"
        let start = body[isTrip ? "date" : "checkInDate"].text ?? ""
        let end = body[isTrip ? "date" : "checkOutDate"].text ?? ""
        guard !start.isEmpty, end >= start else {
            return .refusal(400, "validation_error", "Choose valid dates.")
        }
        if isTrip, !PreviewWork.length(body["origin"], 2 ... 160) || !PreviewWork.length(
            body["destination"],
            2 ... 160
        ) {
            return .refusal(400, "validation_error", "Enter both pickup and destination.")
        }
        if !isTrip, !PreviewWork.length(body["city"], 2 ... 160) {
            return .refusal(400, "validation_error", "Enter the city or work location.")
        }
        // The proof must be in storage, under this request's own key.
        let prefix = "\(person.employeeID ?? "")/proof_\(call.key?.lowercased() ?? "")_"
        let path = body["proof"]["path"].text ?? ""
        let uploaded = state.tables["uploaded"] ?? []
        guard path.hasPrefix(prefix), uploaded.contains(.string(path)) else {
            return .refusal(400, "validation_error", "Attach the receipt or proof file.")
        }
        var row = serviceRow(id, isTrip ? "transportation" : "accommodation", (start, end))
        row[owner] = .string(person.rawValue)
        row["employeeName"] = .string(person.name)
        row["reason"] = body.has("note") ? body["note"] : nil
        row["proofName"] = body["proof"]["name"]
        let amount = body.has("amountEgp") ? body["amountEgp"] : nil
        if isTrip {
            row["transportation"] = [
                "tripKind": body["tripKind"], "origin": body["origin"], "destination": body["destination"],
                "amountEgp": amount,
            ]
        } else {
            let guests = body.has("guests") ? body["guests"] : 1
            row["accommodation"] = [
                "stayKind": body["stayKind"], "city": body["city"], "guests": guests, "nights": 1, "amountEgp": amount,
            ]
        }
        rows.insert(row, at: 0)
        return .success(["id": id])
    }

    /// A waiting request, as it is when sent.
    private static func detailsRow(_ id: PreviewJSON, _ field: String, _ value: PreviewJSON) -> PreviewJSON {
        [
            "id": id, "field": .string(field), "value": value, "reason": nil, "status": "pending", "note": nil,
            "createdAt": .string(PreviewClock.instant(-2)), "decidedAt": nil,
        ]
    }

    private static func serviceRow(
        _ id: PreviewJSON, _ kind: String, _ days: (start: String, end: String)
    ) -> PreviewJSON {
        [
            "id": id, "kind": .string(kind), "status": "pending", "startDate": .string(days.start),
            "endDate": .string(days.end), "reason": nil, "note": nil, "createdAt": .string(PreviewClock.instant(-3)),
            "decidedAt": nil, "proofName": nil, "transportation": nil, "accommodation": nil,
        ]
    }

    /// The sample employee's answered request and a colleague's waiting one.
    private static func detailsSeed() -> [PreviewJSON] {
        var mine = detailsRow(.string(PreviewClock.id(8501)), "job_title", "Senior Designer")
        mine[owner] = .string(PreviewPerson.employee.rawValue)
        mine["employeeName"] = .string(PreviewPerson.employee.name)
        mine["status"] = "declined"
        mine["note"] = "The title changes with your next review."
        var colleague = detailsRow(.string(PreviewClock.id(8502)), "phone", "0100 000 0000")
        colleague["employeeName"] = "Youssef Example"
        return [mine, colleague]
    }

    private static func servicesSeed() -> [PreviewJSON] {
        let day = PreviewClock.day(3)
        var mine = serviceRow(.string(PreviewClock.id(8551)), "transportation", (day, day))
        mine[owner] = .string(PreviewPerson.employee.rawValue)
        mine["employeeName"] = .string(PreviewPerson.employee.name)
        var colleague = serviceRow(.string(PreviewClock.id(8552)), "transportation", (day, day))
        colleague["employeeName"] = "Nour Example"
        return [mine, colleague].map { row in
            var row = row
            row["proofName"] = "receipt.pdf"
            row["transportation"] = [
                "tripKind": "round_trip", "origin": "Head office", "destination": "Client site", "amountEgp": 250,
            ]
            return row
        }
    }
}
#endif
