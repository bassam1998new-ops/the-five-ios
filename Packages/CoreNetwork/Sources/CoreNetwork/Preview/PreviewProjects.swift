#if DEBUG
import Foundation

enum PreviewProjects {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("projects"), let pieces = call.pieces(after: "/v1/projects"),
              let person = call.person
        else { return nil }
        guard PreviewWork.isWide("projects", person, state) else { return PreviewWork.forbidden }
        let rows = state.rows("projects") { seed() }
        switch (call.method, pieces.count) {
        case ("GET", 0):
            let wanted = call.query["status"] ?? "all"
            let shown = rows.filter { $0["archived"] != true && (wanted == "all" || $0["status"].text == wanted) }
            return .success(["projects": .array(shown), "canManage": true])
        case ("POST", 0):
            return create(call, &state)
        case ("GET", 1), ("PATCH", 1):
            guard let index = rows.firstIndex(where: { $0["id"].text == pieces[0] && $0["archived"] != true })
            else { return PreviewWork.missing }
            return call.method == "GET" ? .success(detail(rows[index], &state)) : update(call, index, &state)
        case ("POST", 2), ("DELETE", 3):
            guard pieces[1] == "members",
                  rows.contains(where: { $0["id"].text == pieces[0] && $0["archived"] != true })
            else { return PreviewWork.missing }
            return pieces.count == 2
                ? PreviewProjectMembers.add(call, pieces[0], &state)
                : PreviewProjectMembers.remove(pieces[2], pieces[0], &state)
        default: return nil
        }
    }

    private static func create(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard PreviewWork.length(call.body["name"], 1 ... 200), call.body["status"].text != nil
        else { return PreviewWork.invalid }
        var row = project(PreviewWork.newID(7250, &state), "", "active", start: nil, due: nil)
        PreviewWork.apply(call.body, ["name", "status", "startDate", "dueDate"], to: &row)
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["projects", default: []].append(row)
        return .created(detail(row, &state))
    }

    private static func update(_ call: PreviewRequest, _ index: Int, _ state: inout PreviewState) -> PreviewReply {
        var row = state.tables["projects", default: []][index]
        if let expected = call.body["expectedUpdatedAt"].text, expected != row["updatedAt"].text {
            return PreviewWork.stale
        }
        PreviewWork.apply(call.body, ["name", "status", "startDate", "dueDate", "archived"], to: &row)
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["projects"]?[index] = row
        return .success(detail(row, &state))
    }

    private static func detail(_ row: PreviewJSON, _ state: inout PreviewState) -> PreviewJSON {
        var full = row
        full["members"] = .array(PreviewProjectMembers.list(row["id"].text, &state))
        full["canChangeMembers"] = true
        full["canManage"] = true
        return full
    }

    private static func project(
        _ id: PreviewJSON, _ name: String, _ status: String, start: Int?, due: Int?
    ) -> PreviewJSON {
        [
            "id": id, "name": .string(name), "status": .string(status),
            "startDate": start.map { .string(PreviewClock.day($0)) } ?? .null,
            "dueDate": due.map { .string(PreviewClock.day($0)) } ?? .null,
            "updatedAt": "2030-01-01T00:00:00Z", "createdAt": "2030-01-01T00:00:00Z",
        ]
    }

    private static func seed() -> [PreviewJSON] {
        [
            project(.string(PreviewClock.id(7201)), "Sample office move", "active", start: -20, due: 40),
            project(.string(PreviewClock.id(7202)), "Sample hiring drive", "on_hold", start: nil, due: nil),
            project(.string(PreviewClock.id(7203)), "Sample handbook", "done", start: -90, due: -10),
        ]
    }
}
#endif
