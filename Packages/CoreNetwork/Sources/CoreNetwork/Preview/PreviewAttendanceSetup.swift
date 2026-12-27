#if DEBUG
import Foundation

/// Everyone's attendance, places, shifts and working days, only for someone whose attendance reach
/// is everyone.
enum PreviewAttendanceSetup {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/attendance"), let person = call.person,
              state.features.contains("attendance_team"), let area = pieces.first, isOffered(area, pieces)
        else { return nil }
        guard reachesEveryone(person, state) else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        switch area {
        case "team": return team(call, Array(pieces.dropFirst()))
        case "places": return place(call, Array(pieces.dropFirst()), &state)
        case "shifts": return PreviewSchedules.shift(call, Array(pieces.dropFirst()), &state)
        case "working-days": return PreviewSchedules.week(call, Array(pieces.dropFirst()), &state)
        default: return nil
        }
    }

    private static func isOffered(_ area: String, _ pieces: [String]) -> Bool {
        switch area {
        case "team": pieces.count > 1
        // The plain list and adding a place are older routes with their own file.
        case "places": pieces.count > 1
        case "shifts", "working-days": true
        default: false
        }
    }

    static func reachesEveryone(_ person: PreviewPerson, _ state: PreviewState) -> Bool {
        (state.reachChanges[person]?["fingerprint"] ?? person.reaches["fingerprint"]) == "all"
    }

    // MARK: Everyone's attendance

    struct Person {
        let number: Int
        let name: String
        let position: String?

        var id: PreviewJSON {
            .string(PreviewClock.id(number))
        }
    }

    static let people = [
        Person(number: 201, name: "Mona Sample", position: "Designer"),
        Person(number: 202, name: "Karim Sample", position: "Accountant"),
        Person(number: 203, name: "Nour Sample", position: nil),
    ]

    private static func team(_ call: PreviewRequest, _ pieces: [String]) -> PreviewReply? {
        guard call.method == "GET" else { return nil }
        switch pieces.count {
        case 1 where pieces[0] == "people":
            let rows: [PreviewJSON] = people.map { person in
                let position = person.position.map(PreviewJSON.string) ?? .null
                return ["employeeId": person.id, "name": .string(person.name), "position": position]
            }
            return .success(["people": .array(rows)])
        case 1 where pieces[0] == "day": return day(call)
        case 3 where pieces[0] == "people" && pieces[2] == "month": return month(call, pieces[1])
        case 3 where pieces[0] == "people" && pieces[2] == "manual-entry-eligibility":
            return eligibility(call, pieces[1])
        default: return nil
        }
    }

    private static func instant(_ day: String, _ clock: String) -> PreviewJSON {
        .string("\(day)T\(clock):00+02:00")
    }

    private static func day(_ call: PreviewRequest) -> PreviewReply {
        guard let date = call.query["date"], ServerDate.isDay(date) else {
            return .refusal(400, "validation_error", "Choose a day.")
        }
        func row(_ index: Int, _ state: String, _ firstIn: String?, _ late: Double?) -> PreviewJSON {
            [
                "employeeId": people[index].id, "name": .string(people[index].name),
                "state": .string(state), "firstIn": firstIn.map { .string("\(date)T\($0):00Z") } ?? .null,
                "lastOut": .null, "lateMin": late.map(PreviewJSON.number) ?? .null,
            ]
        }
        let rows = [
            row(0, "present", "07:00", nil), row(1, "present", "07:25", 25),
            row(2, "on_leave", nil, nil),
        ]
        var result: PreviewJSON = [
            "date": .string(date), "evaluatedForCairoDate": .string(PreviewClock.day(0)),
            "numbers": ["present": 2, "late": 1, "missing": 0, "pending": 0, "onLeave": 1],
            "people": .array(rows),
        ]
        if let id = call.query["employeeId"] {
            result["person"] = rows.first { $0["employeeId"].text == id } ?? .null
        }
        return .success(result)
    }

    private static func eligibility(_ call: PreviewRequest, _ id: String) -> PreviewReply {
        let today = PreviewClock.day(0)
        guard let date = call.query["date"], ManualAttendanceEligibility.isReviewDate(date, evaluatedOn: today)
        else { return .refusal(400, "validation_error", "Choose a previous day.") }
        guard people.contains(where: { PreviewClock.id($0.number) == id })
        else { return .refusal(404, "not_found", "This was not found.") }
        return .success([
            "employeeId": .string(id), "date": .string(date), "evaluatedForCairoDate": .string(today),
            "reviewEligible": false,
        ])
    }

    private static func month(_ call: PreviewRequest, _ id: String) -> PreviewReply {
        guard let month = call.query["month"], ServerDate.isMonth(month),
              let person = people.first(where: { PreviewClock.id($0.number) == id })
        else { return .refusal(404, "not_found", "This was not found.") }
        let days: [PreviewJSON] = [("01", "present"), ("02", "late"), ("03", "absent")].map { number, state in
            let date = "\(month)-\(number)"
            let attended = state != "absent"
            return [
                "date": .string(date), "state": .string(state),
                "firstIn": attended ? instant(date, state == "late" ? "09:25" : "09:00") : .null,
                "lastOut": attended ? instant(date, "17:00") : .null,
                "minutes": attended ? .number(state == "late" ? 455 : 480) : .null,
                "lateMin": state == "late" ? 25 : .null,
            ]
        }
        return .success([
            "month": .string(month), "person": ["employeeId": .string(id), "name": .string(person.name)],
            "summary": ["hours": "15h 35m"], "days": .array(days),
        ])
    }

    // MARK: Places

    static func seedPlaces() -> [PreviewJSON] {
        [
            [
                "id": .string(PreviewClock.id(8001)), "name": "Sample Office", "lat": 30.05, "lng": 31.23,
                "radiusMeters": 150, "active": true,
            ],
            ["id": .string(PreviewClock.id(8002)), "name": "Warehouse", "active": true],
        ]
    }

    private static func place(
        _ call: PreviewRequest, _ pieces: [String], _ state: inout PreviewState
    ) -> PreviewReply? {
        var rows = state.rows("places", seed: seedPlaces)
        if call.method == "GET", pieces == ["setup"] {
            return .success(["places": .array(rows.map(setup))])
        }
        guard let id = pieces.first, let index = rows.firstIndex(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "This was not found.")
        }
        var row = rows[index]
        let reply: PreviewReply
        switch (call.method, pieces.dropFirst().first) {
        case ("PATCH", nil):
            guard let name = call.body["name"].text, (1 ... 80).contains(name.count) else {
                return .refusal(400, "validation_error", "The request is not valid.")
            }
            if rows.contains(where: { $0["id"].text != id && $0["name"].text == name }) {
                return .refusal(409, "conflict", "A workplace location with this name already exists.")
            }
            row["name"] = .string(name)
            rows[index] = row
            reply = .success(["placeId": .string(id)])
        case ("POST", "pin"):
            guard let lat = call.body["lat"].double, let lng = call.body["lng"].double,
                  let radius = call.body["radiusM"].double, (20 ... 1000).contains(radius)
            else { return .refusal(400, "validation_error", "The request is not valid.") }
            row["lat"] = .number(lat)
            row["lng"] = .number(lng)
            row["radiusMeters"] = .number(radius)
            rows[index] = row
            reply = .success(["saved": true])
        case ("DELETE", nil):
            // The office has attendance against it.
            if id == PreviewClock.id(8001) {
                return .refusal(409, "conflict", "This place is still in use, so it cannot be deleted.")
            }
            rows.remove(at: index)
            reply = .success(["deleted": true])
        default: return nil
        }
        state.tables["places"] = rows
        return reply
    }

    private static func setup(_ row: PreviewJSON) -> PreviewJSON {
        var pins: [PreviewJSON] = []
        if row["lat"] != .null {
            pins.append([
                "id": row["id"], "name": row["name"], "lat": row["lat"], "lng": row["lng"],
                "radiusM": row["radiusMeters"],
            ])
        }
        return [
            "id": row["id"], "name": row["name"], "checkpoints": .array(pins),
            "spot": ["photos": 0, "ready": false],
        ]
    }
}
#endif
