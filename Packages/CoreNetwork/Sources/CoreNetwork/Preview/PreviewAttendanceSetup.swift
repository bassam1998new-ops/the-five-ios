#if DEBUG
import Foundation

/// Everyone's attendance, places, shifts and working days: the routes the server passes to the
/// website. It offers them with check-in, and only to someone whose check-in reach is everyone.
enum PreviewAttendanceSetup {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/attendance"), let person = call.person,
              state.features.contains("checkin"), let area = pieces.first, isOffered(area, pieces)
        else { return nil }
        guard reachesEveryone(person, state) else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        switch area {
        case "team": return team(call, Array(pieces.dropFirst()))
        default: return nil
        }
    }

    private static func isOffered(_ area: String, _ pieces: [String]) -> Bool {
        area == "team" && pieces.count > 1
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
        return .success([
            "date": .string(date), "evaluatedForCairoDate": .string(PreviewClock.day(0)),
            "numbers": ["present": 2, "late": 1, "missing": 0, "pending": 0, "onLeave": 1],
            "people": [row(0, "present", "07:00", nil), row(1, "present", "07:25", 25), row(2, "on_leave", nil, nil)],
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
}
#endif
