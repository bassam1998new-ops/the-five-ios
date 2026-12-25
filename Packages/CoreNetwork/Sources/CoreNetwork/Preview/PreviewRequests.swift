#if DEBUG
import Foundation

/// A person's own requests to People HR: changes to their details, transport and accommodation.
enum PreviewRequests {
    private static let details = "detailsRequests"
    private static let services = "serviceRequests"

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person, let pieces = call.pieces(after: "/v1/requests"), let area = pieces.first
        else { return nil }
        guard person.employeeID != nil else {
            return .refusal(404, "not_found", "No employee record is linked to this account.")
        }
        let table = "\(area == "details" ? details : services) \(person.rawValue)"
        var rows = state.rows(table) { area == "details" ? detailsSeed(person) : servicesSeed(person) }
        defer { state.tables[table] = rows }
        switch (call.method, pieces.count) {
        case ("GET", 1):
            return .success(["requests": .array(rows)])
        case ("POST", 1):
            let id = PreviewWork.newID(8600, &state)
            if area == "details" {
                return addDetails(call, person, id, &rows)
            }
            return addService(call, person, id, &rows, state)
        case ("POST", 3) where pieces[2] == "cancel":
            guard let index = rows.firstIndex(where: { $0["id"].text == pieces[1] }) else {
                return PreviewWork.missing
            }
            guard rows[index]["canCancel"] == true else {
                return .refusal(409, "conflict", "This request was already answered.")
            }
            rows[index]["status"] = "cancelled"
            rows[index]["canCancel"] = false
            return .success(["id": rows[index]["id"]])
        default:
            return nil
        }
    }

    private static func addDetails(
        _ call: PreviewRequest, _ person: PreviewPerson, _ id: PreviewJSON, _ rows: inout [PreviewJSON]
    ) -> PreviewReply {
        guard PreviewWork.length(call.body["value"], 1 ... 500), let field = call.body["field"].text else {
            return PreviewWork.invalid
        }
        guard !rows.contains(where: { $0["status"] == "pending" && $0["field"].text == field }) else {
            return .refusal(409, "conflict", "A request for this is already waiting.")
        }
        var row = detailsRow(id, person, field, call.body["value"])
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
        var row = serviceRow(id, person, isTrip ? "transportation" : "accommodation", (start, end))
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
    private static func detailsRow(
        _ id: PreviewJSON, _ person: PreviewPerson, _ field: String, _ value: PreviewJSON
    ) -> PreviewJSON {
        [
            "id": id, "field": .string(field), "value": value, "reason": nil, "status": "pending", "note": nil,
            "createdAt": .string(PreviewClock.instant(-2)), "decidedAt": nil, "employeeName": .string(person.name),
            "canCancel": true, "canDecide": false,
        ]
    }

    private static func serviceRow(
        _ id: PreviewJSON, _ person: PreviewPerson, _ kind: String, _ days: (start: String, end: String)
    ) -> PreviewJSON {
        [
            "id": id, "kind": .string(kind), "status": "pending", "startDate": .string(days.start),
            "endDate": .string(days.end), "reason": nil, "note": nil, "createdAt": .string(PreviewClock.instant(-3)),
            "decidedAt": nil, "employeeName": .string(person.name), "proofName": nil, "transportation": nil,
            "accommodation": nil, "canCancel": true, "canDecide": false,
        ]
    }

    private static func detailsSeed(_ person: PreviewPerson) -> [PreviewJSON] {
        let id = PreviewJSON.string(PreviewClock.id(8500 + person.number))
        var row = detailsRow(id, person, "job_title", "Senior Designer")
        row["status"] = "declined"
        row["canCancel"] = false
        row["note"] = "The title changes with your next review."
        return [row]
    }

    private static func servicesSeed(_ person: PreviewPerson) -> [PreviewJSON] {
        let id = PreviewJSON.string(PreviewClock.id(8550 + person.number))
        var row = serviceRow(id, person, "transportation", (PreviewClock.day(3), PreviewClock.day(3)))
        row["proofName"] = "receipt.pdf"
        row["transportation"] = [
            "tripKind": "round_trip", "origin": "Head office", "destination": "Client site", "amountEgp": 250,
        ]
        return [row]
    }
}
#endif
