#if DEBUG
import Foundation

/// Interviews and hiring links.
enum PreviewHiringSchedule {
    static func interviews(
        _ call: PreviewRequest, _ rest: [String], _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply? {
        let records = PreviewHiring.may("pipeline", person, state)
        let shown = { (row: PreviewJSON) -> PreviewJSON in
            var row = row
            let isOpen = row["status"] == "proposed" || row["status"] == "scheduled"
            row["canRecordOutcome"] = .bool(records && row["status"] == "scheduled")
            row["canReschedule"] = .bool(isOpen)
            row["canCancel"] = .bool(isOpen)
            return row
        }
        let scopedFixture = state.features.contains("application-interviews-fixture")
        let rows = state.rows(PreviewHiring.interviewTable) {
            scopedFixture ? PreviewHiringSeed.applicationInterviews() : PreviewHiringSeed.interviews()
        }
        if rest.isEmpty {
            switch call.method {
            case "GET":
                let found = rows.filter {
                    (call.query["status"] == nil || $0["status"].text == call.query["status"])
                        && (call.query["applicationId"] == nil
                            || $0["applicationId"].text == call.query["applicationId"])
                }
                return PreviewHiring.list("interviews", found.map(shown), call)
            case "POST": return schedule(call.body, rows, shown, &state)
            default: return nil
            }
        }
        guard call.method == "PATCH", rest.count == 1,
              let index = rows.firstIndex(where: { $0["id"].text == rest[0] }),
              case let .object(changes) = call.body
        else { return PreviewHiring.notFound() }
        var row = rows[index]
        guard row["status"] == "proposed" || row["status"] == "scheduled" else {
            return .refusal(409, "conflict", "This interview is already closed.")
        }
        if ["completed", "no_show"].contains(changes["status"]?.text), shown(row)["canRecordOutcome"] != true {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        for (key, value) in changes {
            row[key] = value == "" ? .null : value
        }
        if scopedFixture { row["updatedAt"] = PreviewWork.stamp(&state) }
        state.tables[PreviewHiring.interviewTable]?[index] = row
        return .success(shown(row))
    }

    private static func schedule(
        _ body: PreviewJSON, _ rows: [PreviewJSON], _ shown: (PreviewJSON) -> PreviewJSON,
        _ state: inout PreviewState
    ) -> PreviewReply {
        guard case let .object(fields) = body else { return PreviewHiring.invalid() }
        var row: PreviewJSON = [
            "id": .string(PreviewClock.id(7350 + rows.count)), "applicationId": nil, "kind": "video",
            "status": "scheduled", "title": nil, "roleTitle": nil, "candidateName": nil, "candidateEmail": nil,
            "locationOrLink": nil, "startsAt": nil, "endsAt": nil, "bookedAt": nil, "bookedSlot": nil,
            "archivedAt": nil, "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
        for (key, value) in fields {
            row[key] = value
        }
        state.tables[PreviewHiring.interviewTable] = rows + [row]
        return .created(shown(row))
    }

    static func links(_ call: PreviewRequest, _ rest: [String], _ state: inout PreviewState) -> PreviewReply? {
        let rows = state.rows(PreviewHiring.linkTable, seed: PreviewHiringSeed.links)
        guard rest.isEmpty else { return PreviewHiring.notFound() }
        if call.method == "GET" {
            let found = rows.filter {
                (call.query["roleId"] == nil || $0["roleId"].text == call.query["roleId"])
                    && (call.query["status"] == nil || $0["status"].text == call.query["status"])
            }
            return PreviewHiring.list("links", found, call)
        }
        let body = call.body
        guard call.method == "POST", let label = body["label"].text, (1 ... 160).contains(label.count) else {
            return PreviewHiring.invalid()
        }
        let roles = state.rows(PreviewHiring.roleTable, seed: PreviewHiringSeed.roles)
        guard roles.contains(where: { $0["id"] == body["roleId"] && $0["status"] != "archived" }) else {
            return PreviewHiring.notFound()
        }
        let row: PreviewJSON = [
            "id": .string(PreviewClock.id(7450 + rows.count)), "roleId": body["roleId"], "label": .string(label),
            "labelAr": .string(body["labelAr"].text ?? ""), "channel": .string(body["channel"].text ?? "Other"),
            "status": "active", "isDefault": .bool(body["isDefault"] == true), "archivedAt": nil,
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
        state.tables[PreviewHiring.linkTable] = [row] + rows
        return .created(row)
    }
}
#endif
