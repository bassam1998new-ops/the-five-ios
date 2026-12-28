#if DEBUG
import Foundation

enum PreviewHiringRoles {
    static func handle(_ call: PreviewRequest, _ rest: [String], _ state: inout PreviewState) -> PreviewReply? {
        let rows = state.rows(PreviewHiring.roleTable, seed: PreviewHiringSeed.roles)
        if rest.isEmpty {
            switch call.method {
            case "GET":
                let status = call.query["status"]
                let found = rows.filter {
                    (status == nil || $0["status"].text == status)
                        && PreviewHiring.matches($0["title"], call.query["q"])
                }
                return PreviewHiring.list("roles", found, call)
            case "POST": return create(call.body, rows, &state)
            default: return nil
            }
        }
        guard let index = rows.firstIndex(where: { $0["id"].text == rest[0] }) else {
            return PreviewHiring.notFound()
        }
        let row = rows[index]
        switch (call.method, rest.count) {
        case ("GET", 1):
            let applications = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
            let count = applications.filter { $0["roleId"] == row["id"] }.count
            return .success(["role": row, "applicationCount": .number(Double(count))])
        case ("PATCH", 1):
            return update(call.body, row, at: index, &state)
        case ("POST", 2) where rest[1] == "archive":
            var next = row
            next["status"] = "archived"
            if next["archivedAt"] == .null {
                next["archivedAt"] = .string(PreviewClock.now)
            }
            state.tables[PreviewHiring.roleTable]?[index] = next
            return .success(["id": next["id"], "status": "archived", "archivedAt": next["archivedAt"]])
        default:
            return nil
        }
    }

    private static func create(
        _ body: PreviewJSON, _ rows: [PreviewJSON], _ state: inout PreviewState
    ) -> PreviewReply {
        guard let title = body["title"].text else { return PreviewHiring.invalid() }
        var row = PreviewHiringSeed.role(7050 + rows.count, title, "", status: "open", salary: nil)
        for key in ["dept", "city", "seniority", "experience", "deadline"] {
            row[key] = .null
        }
        row["skills"] = []
        row["vacancies"] = 1
        row = merged(body, into: row)
        if let refusal = check(row) {
            return refusal
        }
        state.tables[PreviewHiring.roleTable] = [row] + rows
        return .created(row)
    }

    private static func update(
        _ body: PreviewJSON, _ row: PreviewJSON, at index: Int, _ state: inout PreviewState
    ) -> PreviewReply {
        guard row["status"] != "archived" else {
            return .refusal(409, "conflict", "This role is archived.")
        }
        let next = merged(body, into: row)
        if let refusal = check(next) {
            return refusal
        }
        state.tables[PreviewHiring.roleTable]?[index] = next
        return .success(next)
    }

    /// Only the fields that were sent change. An emptied text is stored as none.
    private static func merged(_ body: PreviewJSON, into row: PreviewJSON) -> PreviewJSON {
        guard case let .object(fields) = body else { return row }
        var row = row
        for (key, value) in fields {
            row[key] = value == "" ? .null : value
        }
        return row
    }

    private static func check(_ row: PreviewJSON) -> PreviewReply? {
        guard let title = row["title"].text, (1 ... 200).contains(title.count) else {
            return PreviewHiring.invalid("Enter a role title.")
        }
        if let low = row["salaryMin"].double, let high = row["salaryMax"].double, low > high {
            return PreviewHiring.invalid("The minimum salary is above the maximum.")
        }
        return nil
    }
}
#endif
