#if DEBUG
import Foundation

/// Adding and saving the invented staff records, with a few of the server's field rules.
enum PreviewPeopleRecords {
    /// The request's names beside the record's.
    private static let columns = [
        ("name", "name"), ("email", "email"), ("phone", "phone"), ("nationalId", "nationalId"), ("code", "code"),
        ("department", "department"), ("position", "title"), ("branch", "branch"),
    ]

    static func options(_ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        let rows = PreviewPeople.rows(&state)
        func distinct(_ column: String) -> PreviewJSON {
            .array(Set(rows.compactMap { $0[column].text }).sorted().map(PreviewJSON.string))
        }
        return .success([
            "departments": distinct("department"), "branches": distinct("branch"),
            "canAdd": .bool(PreviewPeople.canEdit(person, state)),
            "canInvite": .bool(PreviewPeople.canEdit(person, state)),
        ])
    }

    static func add(_ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        guard PreviewPeople.canEdit(person, state) else { return PreviewPeople.denied() }
        var rows = PreviewPeople.rows(&state)
        if let refusal = refusal(call.body, "", rows) {
            return refusal
        }
        let id = PreviewClock.id(300 + rows.count)
        var row: PreviewJSON = [
            "id": .string(id), "personId": .string(id), "status": "active", "endDate": .null,
            "managerId": .null, "managerName": .null,
        ]
        for (field, column) in columns {
            row[column] = filled(call.body[field])
        }
        row["startDate"] = call.body["startDate"]
        row["birthDate"] = call.body["birthDate"]
        rows.append(row)
        state.tables["people"] = rows
        return .success(["orgId": .string(PreviewClock.id(1)), "id": .string(id)])
    }

    static func save(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard PreviewPeople.canEdit(person, state) else { return PreviewPeople.denied() }
        var rows = PreviewPeople.rows(&state)
        guard let index = rows.firstIndex(where: { $0["id"].text == id }) else { return PreviewWork.missing }
        if let refusal = refusal(call.body, id, rows) {
            return refusal
        }
        var row = rows[index]
        for (field, column) in columns where call.body[field].text != nil {
            row[column] = filled(call.body[field])
        }
        for field in ["startDate", "birthDate", "managerId"] {
            row[field] = call.body[field]
        }
        let manager = rows.first { $0["id"] == row["managerId"] }
        row["managerName"] = manager?["name"] ?? .null
        rows[index] = row
        state.tables["people"] = rows
        return .success(["orgId": .string(PreviewClock.id(1)), "updated": true])
    }

    private static func filled(_ value: PreviewJSON) -> PreviewJSON {
        value.text?.isEmpty == false ? value : .null
    }

    private static func refusal(_ body: PreviewJSON, _ id: String, _ rows: [PreviewJSON]) -> PreviewReply? {
        guard let email = body["email"].text, !email.isEmpty else { return nil }
        if !email.contains("@") {
            return .refusal(400, "validation_error", "Enter a valid email address.")
        }
        let taken = rows.contains { $0["id"].text != id && $0["email"].text?.lowercased() == email.lowercased() }
        return taken
            ? .refusal(409, "conflict", "A person with this email already exists in this workspace.")
            : nil
    }
}
#endif
