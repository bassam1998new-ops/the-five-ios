#if DEBUG
import Foundation

/// Corrections answer as the real server does. The month needs the `attendance`
/// feature, because the real server does not offer it yet; the places need `checkin`.
enum PreviewAttendance {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/attendance"), let person = call.person else { return nil }
        if isOwnCorrection(call) {
            return corrections(call, person, &state)
        }
        // The places answer with check-in; the person's own month with attendance.
        if pieces.first == "places" {
            return state.features.contains("checkin") && ["GET", "POST"].contains(call.method) && pieces.count == 1
                ? places(call, person, &state) : nil
        }
        guard state.features.contains("attendance") else { return nil }
        return call.method == "GET" && pieces.first == "me" ? own(call, person, day: pieces.count > 1) : nil
    }

    // MARK: Corrections

    /// Only the person's own two routes: HR's list and decisions are answered elsewhere.
    private static func isOwnCorrection(_ call: PreviewRequest) -> Bool {
        let route = call.method + " " + call.path
        return ["GET /v1/attendance/corrections/me", "POST /v1/attendance/corrections"].contains(route)
    }

    private static func corrections(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply? {
        guard let employee = person.employeeID else {
            return .refusal(404, "not_found", "Your account is not linked to an employee record. Ask HR.")
        }
        let table = "corrections-\(employee)"
        let rows = state.rows(table) { seed() }
        switch (call.method, call.path) {
        case ("GET", "/v1/attendance/corrections/me"):
            return .success(["items": .array(rows)])
        case ("POST", "/v1/attendance/corrections"):
            return create(call, table, rows, &state)
        default: return nil
        }
    }

    private static func create(
        _ call: PreviewRequest, _ table: String, _ rows: [PreviewJSON], _ state: inout PreviewState
    ) -> PreviewReply {
        let body = call.body
        guard let day = body["date"].text, ServerDate.isDay(day), let time = body["time"].text,
              time.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil,
              let kind = body["kind"].text, PunchKind(rawValue: kind) != nil,
              let reason = body["reason"].text, (3 ... 1000).contains(reason.count)
        else { return .refusal(400, "validation_error", "Choose a valid time and write a short reason.") }
        guard day <= PreviewClock.day(0), day >= PreviewClock.day(-60) else {
            return .refusal(
                400, "validation_error", "Choose a day in the last 60 days, not before your start date."
            )
        }
        let id = PreviewClock.id(7000 + rows.count)
        let row: PreviewJSON = [
            "id": .string(id), "kind": .string(kind), "date": .string(day), "time": .string(time),
            "status": "pending", "reason": .string(reason), "question": nil, "decisionNote": nil,
            "decidedAt": nil, "createdAt": .string(PreviewClock.now),
        ]
        state.tables[table] = [row] + rows
        return .success(["id": .string(id), "status": "pending"])
    }

    private static func seed() -> [PreviewJSON] {
        [
            [
                "id": .string(PreviewClock.id(6001)), "kind": "in", "date": .string(PreviewClock.day(-2)),
                "time": "09:05", "status": "pending", "reason": "The door reader was off.",
                "question": "Which door did you use?", "decisionNote": nil, "decidedAt": nil,
                "createdAt": .string(PreviewClock.instant(-2)),
            ],
            [
                "id": .string(PreviewClock.id(6002)), "kind": "out", "date": .string(PreviewClock.day(-9)),
                "time": "17:30", "status": "rejected", "reason": "I left after the meeting.", "question": nil,
                "decisionNote": "The visitor log shows 16:00.", "decidedAt": .string(PreviewClock.instant(-7)),
                "createdAt": .string(PreviewClock.instant(-8)),
            ],
        ]
    }

    // MARK: Own month and day

    private static func own(_ call: PreviewRequest, _ person: PreviewPerson, day: Bool) -> PreviewReply {
        guard person.employeeID != nil else { return .refusal(404, "not_found", "This was not found.") }
        if day {
            guard let date = call.query["date"], ServerDate.isDay(date) else {
                return .refusal(400, "validation_error", "Choose a day.")
            }
            var row = record(date, status: "late")
            row["correctionPending"] = .bool(date == PreviewClock.day(-2))
            row["events"] = [
                [
                    "id": "event-1", "kind": "in", "recordedAt": row["checkInAt"], "source": "gps",
                    "placeName": "Sample Office",
                ],
                [
                    "id": "event-2", "kind": "out", "recordedAt": row["checkOutAt"], "source": nil,
                    "placeName": nil,
                ],
            ]
            return .success(row)
        }
        guard let month = call.query["month"], ServerDate.isMonth(month) else {
            return .refusal(400, "validation_error", "Choose a month.")
        }
        let today = PreviewClock.day(0)
        let days = (1 ... 3).map { String(format: "%@-%02d", month, $0) }.filter { $0 <= today }
        return .success([
            "month": .string(month),
            "summary": [
                "present": .number(Double(days.count)), "late": 1, "absent": 0, "leave": 0,
                "totalMinutes": .number(Double(days.count * 480)),
            ],
            "days": .array(days.map { record($0, status: "present") }),
        ])
    }

    /// 09:10 to 17:10 at the workplace, written with the zone offset the server uses.
    private static func record(_ day: String, status: String) -> PreviewJSON {
        let noon = WorkplaceTime.noon(of: day) ?? Date()
        let start = noon.addingTimeInterval(-170 * 60)
        return [
            "date": .string(day), "status": .string(status),
            "checkInAt": .string(start.formatted(.iso8601)),
            "checkOutAt": .string(start.addingTimeInterval(8 * 3600).formatted(.iso8601)),
            "workedMinutes": 480, "placeName": "Sample Office",
        ]
    }

    // MARK: Places

    private static func places(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard PreviewAttendanceSetup.reachesEveryone(person, state) else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        let office: PreviewJSON = [
            "id": .string(PreviewClock.id(8001)), "name": "Sample Office", "lat": 30.05, "lng": 31.23,
            "radiusMeters": 150, "active": true,
        ]
        let rows = state.rows("places") { [office] }
        guard call.method == "POST" else { return .success(["places": .array(rows)]) }
        let body = call.body
        guard let name = body["name"].text, (1 ... 160).contains(name.count),
              let lat = body["lat"].double, (-90 ... 90).contains(lat),
              let lng = body["lng"].double, (-180 ... 180).contains(lng),
              let radius = body["radiusMeters"].double, (10 ... 10000).contains(radius)
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        var row = body
        row["id"] = .string(PreviewClock.id(8001 + rows.count))
        if row["active"] == .null {
            row["active"] = true
        }
        state.tables["places"] = rows + [row]
        return .created(row)
    }
}
#endif
