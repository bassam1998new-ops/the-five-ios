#if DEBUG
import Foundation

enum PreviewCalendar {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("calendar"), let pieces = call.pieces(after: "/v1/calendar/events"),
              let person = call.person
        else { return nil }
        guard PreviewWork.isWide("calendar", person, state) else { return PreviewWork.forbidden }
        let busyFixture = state.features.contains("calendar-busy-fixture")
        let rows = state.rows("calendar") { busyFixture ? busyMonth() : seed() }
        switch (call.method, pieces.count) {
        case ("GET", 0):
            return list(call, rows)
        case ("POST", 0):
            return create(call, person, &state)
        case ("PATCH", 1), ("DELETE", 1):
            guard let index = rows.firstIndex(where: { $0["id"].text == pieces[0] && $0["archived"] != true })
            else { return PreviewWork.missing }
            return change(call, index, &state)
        default: return nil
        }
    }

    private static func instant(_ value: PreviewJSON) -> Date? {
        ServerDate.instant(value.text)
    }

    private static func list(_ call: PreviewRequest, _ rows: [PreviewJSON]) -> PreviewReply {
        let from = ServerDate.instant(call.query["from"]) ?? .distantPast
        let to = ServerDate.instant(call.query["to"]) ?? .distantFuture
        let shown = rows.filter { row in
            guard row["archived"] != true else { return false }
            if let status = call.query["status"], row["status"].text != status {
                return false
            }
            guard let start = instant(row["startsAt"]) else { return true }
            return start >= from && start < to
        }
        return .success(["events": .array(Array(shown.prefix(100))), "canManage": true])
    }

    private static func valid(_ row: PreviewJSON) -> Bool {
        guard PreviewWork.length(row["title"], 1 ... 200), let start = instant(row["startsAt"]),
              let end = instant(row["endsAt"])
        else { return false }
        return end > start
    }

    private static func create(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        var row = event(PreviewWork.newID(7450, &state), person.userID, "", "other", day: 0)
        PreviewWork.apply(call.body, ["title", "startsAt", "endsAt", "kind", "locationOrLink"], to: &row)
        guard valid(row), call.body["startsAt"].text != nil else { return PreviewWork.invalid }
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["calendar", default: []].append(row)
        return .created(row)
    }

    private static func change(_ call: PreviewRequest, _ index: Int, _ state: inout PreviewState) -> PreviewReply {
        var row = state.tables["calendar", default: []][index]
        if call.method == "DELETE" {
            row["archived"] = true
            state.tables["calendar"]?[index] = row
            return .success(["id": row["id"], "deleted": true])
        }
        if let expected = call.body["expectedUpdatedAt"].text, expected != row["updatedAt"].text {
            return PreviewWork.stale
        }
        PreviewWork.apply(
            call.body, ["title", "startsAt", "endsAt", "kind", "status", "locationOrLink"], to: &row
        )
        guard valid(row) else { return PreviewWork.invalid }
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["calendar"]?[index] = row
        return .success(row)
    }

    private static func time(_ day: Int, _ clock: String) -> PreviewJSON {
        let date = WorkplaceTime.instant(day: PreviewClock.day(day), clock: clock) ?? Date()
        return .string(CalendarWire.text(date))
    }

    private static func event(
        _ id: PreviewJSON, _ owner: String, _ title: String, _ kind: String, day: Int
    ) -> PreviewJSON {
        [
            "id": id, "ownerId": .string(owner), "title": .string(title), "kind": .string(kind), "status": "booked",
            "startsAt": time(day, "10:00"), "endsAt": time(day, "11:00"), "bookedSlot": nil,
            "locationOrLink": nil, "candidateName": nil, "roleTitle": nil, "applicationId": nil,
            "updatedAt": "2030-01-01T00:00:00Z", "createdAt": "2030-01-01T00:00:00Z",
        ]
    }

    /// DEBUG-only saturated month: one hundred on the first day, one on the last.
    private static func busyMonth() -> [PreviewJSON] {
        let calendar = WorkplaceTime.calendar
        let today = WorkplaceTime.noon(of: PreviewClock.day(0)) ?? Date()
        guard let month = calendar.dateInterval(of: .month, for: today),
              let last = calendar.date(byAdding: .day, value: -1, to: month.end)
        else { return [] }
        let firstDay = WorkplaceTime.day(of: month.start)
        let lastDay = WorkplaceTime.day(of: last)
        return (0 ... 100).map { index in
            let number = 8000 + index
            let day = index < 100 ? firstDay : lastDay
            var row = event(
                .string(PreviewClock.id(number)),
                PreviewPerson.owner.userID,
                "Sample event",
                "phone",
                day: 0
            )
            if let start = WorkplaceTime.instant(day: day, clock: "10:00") {
                row["startsAt"] = .string(CalendarWire.text(start))
                row["endsAt"] = .string(CalendarWire.text(start.addingTimeInterval(3600)))
            }
            return row
        }
    }

    private static func seed() -> [PreviewJSON] {
        let owner = PreviewPerson.owner.userID
        var interview = event(.string(PreviewClock.id(7402)), owner, "Sample interview", "video", day: 0)
        interview["applicationId"] = .string(PreviewClock.id(7490))
        interview["candidateName"] = "Sami Sample"
        interview["roleTitle"] = "Sample analyst"
        return [
            event(.string(PreviewClock.id(7401)), owner, "Sample planning meeting", "in_person", day: 0),
            interview,
            event(.string(PreviewClock.id(7403)), owner, "Sample supplier call", "phone", day: 45),
        ]
    }
}
#endif
