#if DEBUG
import Foundation

enum PreviewAssets {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("assets"), let pieces = call.pieces(after: "/v1/assets"),
              let person = call.person
        else { return nil }
        guard PreviewWork.isWide("assets", person, state) else { return PreviewWork.forbidden }
        let rows = state.rows("assets") { seed() }
        switch (call.method, pieces.count) {
        case ("GET", 0):
            let shown = rows.filter { row in
                row["archived"] != true
                    && (call.query["status"].map { $0 == row["status"].text } ?? true)
                    && (call.query["category"].map { $0 == row["category"].text } ?? true)
                    && (call.query["assignedEmployeeId"].map { $0 == row["assignedEmployeeId"].text } ?? true)
            }
            let limit = min(100, max(1, Int(call.query["limit"] ?? "") ?? 100))
            return .success(["assets": .array(Array(shown.prefix(limit))), "canManage": true])
        case ("GET", 2) where pieces[1] == "events":
            guard let row = rows.first(where: { $0["id"].text == pieces[0] && $0["archived"] != true })
            else { return PreviewWork.missing }
            return events(call, row, &state)
        case ("POST", 0):
            return create(call, rows, &state)
        case ("PATCH", 1):
            guard let index = rows.firstIndex(where: { $0["id"].text == pieces[0] && $0["archived"] != true })
            else { return PreviewWork.missing }
            return update(call, index, &state)
        default: return nil
        }
    }

    private static func events(
        _ call: PreviewRequest, _ asset: PreviewJSON, _ state: inout PreviewState
    ) -> PreviewReply {
        guard let offset = Int(call.query["offset"] ?? "0"), (0 ... 100_000).contains(offset),
              let limit = Int(call.query["limit"] ?? "100"), (1 ... 100).contains(limit)
        else { return PreviewWork.invalid }
        // Independent recorded fixture events. Never manufacture a history from today's holder/status.
        let recorded = state.rows("asset-custody-events") { recordedEvents() }.filter { $0["assetId"] == asset["id"] }
        let page = Array(recorded.dropFirst(offset).prefix(limit)).map { event -> PreviewJSON in
            [
                "id": event["id"], "kind": event["kind"], "employeeId": event["employeeId"],
                "employeeName": event["employeeName"], "note": event["note"], "at": event["at"],
            ]
        }
        let consumed = offset + page.count
        return .success([
            "assetId": asset["id"], "assetUpdatedAt": asset["updatedAt"], "events": .array(page),
            "page": [
                "offset": .number(Double(offset)), "limit": .number(Double(limit)),
                "nextOffset": consumed < recorded.count ? .number(Double(consumed)) : .null,
            ],
        ])
    }

    private static func recordedEvents() -> [PreviewJSON] {
        [
            [
                "id": .string(PreviewClock.id(7701)), "assetId": .string(PreviewClock.id(7602)), "kind": "note",
                "employeeId": nil, "employeeName": nil, "note": "Synthetic custody note",
                "at": .string(PreviewClock.instant(-1)),
            ],
            [
                "id": .string(PreviewClock.id(7702)), "assetId": .string(PreviewClock.id(7602)), "kind": "issued",
                "employeeId": .string(PreviewClock.id(201)), "employeeName": .string(PreviewPerson.employee.name),
                "note": nil, "at": .string(PreviewClock.instant(-30)),
            ],
            [
                "id": .string(PreviewClock.id(7703)), "assetId": .string(PreviewClock.id(7603)), "kind": "retired",
                "employeeId": nil, "employeeName": nil, "note": nil, "at": .string(PreviewClock.instant(-5)),
            ],
        ]
    }

    private static func duplicate(_ code: String?, _ rows: [PreviewJSON], besides id: PreviewJSON) -> Bool {
        guard let code, !code.isEmpty else { return false }
        return rows.contains { $0["id"] != id && $0["code"].text == code && $0["archived"] != true }
    }

    private static var sameCode: PreviewReply {
        .refusal(409, "conflict", "Another asset already has this code.")
    }

    private static func create(
        _ call: PreviewRequest, _ rows: [PreviewJSON], _ state: inout PreviewState
    ) -> PreviewReply {
        guard PreviewWork.length(call.body["name"], 1 ... 200), call.body["status"].text != nil
        else { return PreviewWork.invalid }
        guard !duplicate(call.body["code"].text, rows, besides: .null) else { return sameCode }
        var row = asset(PreviewWork.newID(7650, &state), "", nil, "in_stock", holder: .null)
        PreviewWork.apply(call.body, ["name", "code", "category", "location", "notes", "status"], to: &row)
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["assets", default: []].append(row)
        return .created(row)
    }

    private static func update(_ call: PreviewRequest, _ index: Int, _ state: inout PreviewState) -> PreviewReply {
        let rows = state.tables["assets", default: []]
        var row = rows[index]
        if let expected = call.body["expectedUpdatedAt"].text, expected != row["updatedAt"].text {
            return PreviewWork.stale
        }
        guard !duplicate(call.body["code"].text, rows, besides: row["id"]) else { return sameCode }
        if call.body["archived"] == true, row["assignedEmployeeId"] != .null {
            return .refusal(409, "conflict", "Return this asset before archiving it.")
        }
        let status = call.body["status"].text
        if status == "assigned", row["status"].text != "in_stock" || call.body["assignedEmployeeId"].text == nil {
            return PreviewWork.stale
        }
        PreviewWork.apply(
            call.body,
            [
                "name", "code", "category", "location", "notes", "status", "assignedEmployeeId", "returnedAt",
                "archived",
            ],
            to: &row
        )
        if call.body.has("assignedEmployeeId") {
            row["assignedAt"] = call.body["assignedEmployeeId"] == .null ? .null : .string(PreviewClock.now)
        }
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["assets"]?[index] = row
        return .success(row)
    }

    private static func asset(
        _ id: PreviewJSON, _ name: String, _ code: String?, _ status: String, holder: PreviewJSON
    ) -> PreviewJSON {
        [
            "id": id, "name": .string(name), "code": code.map { .string($0) } ?? .null, "category": "Laptop",
            "location": "Sample office", "notes": nil, "status": .string(status), "assignedEmployeeId": holder,
            "assignedAt": holder == .null ? .null : .string(PreviewClock.instant(-30)), "returnedAt": nil,
            "updatedAt": "2030-01-01T00:00:00Z", "createdAt": "2030-01-01T00:00:00Z",
        ]
    }

    private static func seed() -> [PreviewJSON] {
        var phone = asset(
            .string(PreviewClock.id(7602)), "Sample phone", "PH-001", "assigned",
            holder: .string(PreviewClock.id(201))
        )
        phone["updatedAt"] = "2030-01-01T00:00:00.123456Z"
        return [
            asset(.string(PreviewClock.id(7601)), "Sample laptop", "LT-001", "in_stock", holder: .null),
            phone,
            asset(.string(PreviewClock.id(7603)), "Sample printer", nil, "retired", holder: .null),
        ]
    }
}
#endif
