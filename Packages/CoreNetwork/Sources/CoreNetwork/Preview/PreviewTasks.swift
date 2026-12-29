#if DEBUG
import Foundation

enum PreviewTasks {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("tasks"), let pieces = call.pieces(after: "/v1/tasks"),
              let person = call.person
        else { return nil }
        guard PreviewWork.reach("tasks", person, state) != "none" else { return PreviewWork.forbidden }
        let rows = state.rows("tasks") { seed() }
        let seesAll = PreviewWork.reach("tasks", person, state) == "all"
        func mine(_ row: PreviewJSON) -> Bool {
            seesAll || row["ownerId"].text == person.userID
        }
        switch (call.method, pieces.count) {
        case ("GET", 0):
            return list(call, rows.filter { mine($0) && $0["archived"] != true })
        case ("GET", 2) where pieces[1] == "links":
            guard let row = rows.first(where: { $0["id"].text == pieces[0] && $0["archived"] != true }),
                  mine(row) else { return PreviewWork.missing }
            return links(row, person, &state)
        case ("POST", 0):
            return create(call, person, &state)
        case ("PATCH", 1), ("DELETE", 1):
            guard let index = rows.firstIndex(where: { $0["id"].text == pieces[0] && $0["archived"] != true })
            else { return PreviewWork.missing }
            guard mine(rows[index]) else { return PreviewWork.forbidden }
            return change(call, index, &state)
        default: return nil
        }
    }

    private static func list(_ call: PreviewRequest, _ rows: [PreviewJSON]) -> PreviewReply {
        let wanted = call.query["status"] ?? "all"
        let matching = rows.filter { wanted == "all" || (wanted == "done") == ($0["doneAt"] != .null) }
        let offset = Int(call.query["offset"] ?? "") ?? 0
        let limit = Int(call.query["limit"] ?? "") ?? 100
        return .success(["tasks": .array(Array(matching.dropFirst(offset).prefix(limit)))])
    }

    private static func links(
        _ task: PreviewJSON, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        var entity: PreviewJSON = ["state": "none"]
        var people: [PreviewJSON] = []
        // Separate synthetic link fixtures, not inferred from the task owner, title or current list.
        switch task["id"].text {
        case PreviewClock.id(7101):
            let canReadPeople = PreviewWork.reach("people", person, state) == "all"
            let candidateRow = canReadPeople
                ? PreviewPeople.rows(&state).first(where: { $0["id"].text == PreviewClock.id(201) }) : nil
            if let row = candidateRow {
                entity = ["state": "visible", "kind": "employee", "id": row["id"]]
                people = [["employeeId": row["id"], "name": row["name"]]]
            } else { entity = ["state": "unavailable"] }
        case PreviewClock.id(7102), PreviewClock.id(7105): entity = ["state": "unavailable"]
        default: break
        }
        return .success([
            "taskId": task["id"],
            "taskVersion": task["version"],
            "entity": entity,
            "people": .array(people),
        ])
    }

    private static func create(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard PreviewWork.length(call.body["title"], 1 ... 200), call.body["priority"].text != nil
        else { return PreviewWork.invalid }
        var row = task(PreviewWork.newID(7150, &state), person.userID, "", "normal", day: nil)
        PreviewWork.apply(
            call.body, ["title", "notes", "priority", "dueAt", "dueLocalDate", "dueLocalTime", "dueTimeZone"],
            to: &row
        )
        state.tables["tasks", default: []].append(row)
        return .created(row)
    }

    private static func change(_ call: PreviewRequest, _ index: Int, _ state: inout PreviewState) -> PreviewReply {
        var row = state.tables["tasks", default: []][index]
        if call.method == "DELETE" {
            row["archived"] = true
            state.tables["tasks"]?[index] = row
            return .success(["id": row["id"], "deleted": true])
        }
        if let expected = call.body["expectedVersion"].double, expected != row["version"].double {
            return PreviewWork.stale
        }
        if call.body["title"] != .null, !PreviewWork.length(call.body["title"], 1 ... 200) {
            return PreviewWork.invalid
        }
        PreviewWork.apply(
            call.body, ["title", "notes", "priority", "dueAt", "dueLocalDate", "dueLocalTime", "dueTimeZone"],
            to: &row
        )
        if case let .bool(done) = call.body["done"] {
            row["doneAt"] = done ? .string(PreviewClock.now) : .null
        }
        row["version"] = .number((row["version"].double ?? 0) + 1)
        state.tables["tasks"]?[index] = row
        return .success(row)
    }

    private static func task(
        _ id: PreviewJSON, _ owner: String, _ title: String, _ priority: String, day: Int?
    ) -> PreviewJSON {
        let due = day.map { PreviewJSON.string(PreviewClock.day($0)) } ?? .null
        return [
            "id": id, "ownerId": .string(owner), "title": .string(title), "notes": nil,
            "priority": .string(priority), "dueAt": nil, "dueLocalDate": due, "dueLocalTime": nil,
            "dueTimeZone": day == nil ? .null : "Africa/Cairo", "doneAt": nil, "version": 1,
            "createdAt": .string(PreviewClock.now),
        ]
    }

    private static func seed() -> [PreviewJSON] {
        let owner = PreviewPerson.owner.userID
        let lead = PreviewPerson.lead.userID
        var done = task(.string(PreviewClock.id(7104)), owner, "Sample finished task", "low", day: -2)
        done["doneAt"] = .string(PreviewClock.instant(-1))
        return [
            task(.string(PreviewClock.id(7101)), owner, "Send the sample report", "high", day: -1),
            task(.string(PreviewClock.id(7102)), owner, "Call the sample supplier", "normal", day: 0),
            task(.string(PreviewClock.id(7103)), owner, "Plan the sample offsite", "low", day: 9),
            done,
            task(.string(PreviewClock.id(7105)), lead, "Review the sample rota", "normal", day: nil),
        ]
    }
}
#endif
