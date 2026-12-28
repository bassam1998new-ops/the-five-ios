#if DEBUG
import Foundation

extension PreviewPayroll {
    /// Debug transport only. The app's actual screen still goes through its generated client and request middleware.
    static func payItems(_ call: PreviewRequest, _ path: [String], _ state: inout PreviewState) -> PreviewReply {
        let runID = path[1], personID = path[3]
        guard let run = runs(&state).first(where: { $0["id"].text == runID }),
              items(runID, &state).contains(where: { $0["employeeId"].text == personID }) else { return missing() }
        let table = "payItems-" + runID + "-" + personID
        let versions = "payItemVersions-" + runID
        let version = state.tables[versions]?.first?.double ?? 1
        var rows = state.tables[table] ?? []
        let blocked = run["status"].text != "draft" || run["archived"] == true
        func page(_ current: Double) -> PreviewJSON {
            [
                "runId": .string(runID), "employeeId": .string(personID), "period": run["period"],
                "currency": run["currency"], "inputVersion": .number(current),
                "needsCalculation": .bool(current > 1),
                "blocked": blocked ? "not_draft" : .null, "items": .array(rows),
            ]
        }
        if call.method == "GET", path.count == 5 {
            return .success(page(version))
        }
        guard let key = call.key, let actor = call.person else { return .refusal(400, "invalid", "A key is required.") }
        let keyTable = table + "-" + actor.userID + "-" + key
        if let saved = state.tables[keyTable], saved.count == 3 {
            guard saved[0] == call.body, saved[1] == .string(call.method + call.path) else {
                return .refusal(409, "idempotency_conflict")
            }
            return .success(saved[2])
        }
        guard !blocked, call.body["inputVersion"].double == version else { return .refusal(409, "conflict") }
        if let refusal = mutatePayItem(call, path, currency: run["currency"], rows: &rows) {
            return refusal
        }
        let answer = page(version + 1)
        state.tables[table] = rows
        state.tables[versions] = [.number(version + 1)]
        state.tables[keyTable] = [call.body, .string(call.method + call.path), answer]
        return .success(answer)
    }

    private static func mutatePayItem(
        _ call: PreviewRequest, _ path: [String], currency: PreviewJSON, rows: inout [PreviewJSON]
    ) -> PreviewReply? {
        switch (call.method, path.count) {
        case ("POST", 5):
            guard let kind = call.body["type"].text, ["bonus", "deduction", "advance", "loan"].contains(kind),
                  let amount = call.body["amountMinor"].double, (1 ... 1_000_000_000).contains(amount)
            else {
                return .refusal(400, "invalid")
            }
            let loan = kind == "loan"
            let record: PreviewJSON = [
                "id": .string(UUID().uuidString.lowercased()), "type": .string(kind), "label": call.body["label"],
                "amountMinor": .number(loan ? 0 : amount), "currency": currency,
                "totalMinor": loan ? .number(amount) : .null, "remainingMinor": loan ? .number(amount) : .null,
                "canChange": .bool(kind != "advance"), "canRemove": .bool(!loan),
            ]
            rows.append(record)
        case ("PATCH", 6):
            guard let index = rows.firstIndex(where: { $0["id"].text == path[5] }), rows[index]["canChange"] == true,
                  let amount = call.body["amountMinor"].double else { return missing() }
            if let remaining = rows[index]["remainingMinor"].double, amount > remaining {
                return .refusal(
                    409,
                    "conflict"
                )
            }
            rows[index]["amountMinor"] = .number(amount)
            if let label = call.body["label"].text {
                rows[index]["label"] = .string(label)
            }
        case ("POST", 7) where path[6] == "remove":
            guard let index = rows.firstIndex(where: { $0["id"].text == path[5] }), rows[index]["canRemove"] == true
            else { return missing() }
            rows.remove(at: index)
        default: return missing()
        }
        return nil
    }
}
#endif
