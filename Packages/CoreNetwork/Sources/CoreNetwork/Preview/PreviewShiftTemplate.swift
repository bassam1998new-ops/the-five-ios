#if DEBUG
import CryptoKit
import Foundation

/// Synthetic shared shift editor. The attendance handler rechecks its real fixture scope before every answer,
/// including same-key recovery. The production API's operation returns the whole typed receipt.
enum PreviewShiftTemplate {
    static let shiftID = PreviewClock.id(8501)

    static func current(_ state: inout PreviewState) -> PreviewJSON {
        state.rows("shiftTemplate") {
            [
                [
                    "name": "Morning", "start": "09:00", "end": "17:00", "workdays": [0, 1, 2, 3, 4],
                    "placeId": .string(PreviewClock.id(8001)), "hasBreak": false, "weekdayHours": [],
                    "paidHours": 8, "overtimeAfterHours": 8,
                ],
            ]
        }[0]
    }

    static func handle(
        _ call: PreviewRequest, _ area: String, assigned: [PreviewJSON], state: inout PreviewState
    ) -> PreviewReply? {
        let before = current(&state)
        if call.method == "GET", area == "template" {
            let places = state.rows("places", seed: PreviewAttendanceSetup.seedPlaces).map { place -> PreviewJSON in
                ["placeId": place["id"], "name": place["name"], "live": place["active"]]
            }
            return .success([
                "shiftId": .string(shiftID), "template": before,
                "assigned": .number(Double(assigned.count)), "futureAssigned": 25,
                "places": .array(places),
            ])
        }
        guard call.method == "POST", ["template", "template-preview"].contains(area), let actor = call.person else {
            return nil
        }
        if area == "template-preview" {
            return preview(call, actor: actor.rawValue, before: before, assigned: assigned, state: &state)
        }
        return apply(call, actor: actor.rawValue, before: before, assigned: assigned, state: &state)
    }

    private static func hash(_ value: PreviewJSON) -> String {
        let bytes = (try? JSONSerialization.data(
            withJSONObject: value.foundation,
            options: [.sortedKeys, .fragmentsAllowed]
        )) ?? Data()
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func revision(_ before: PreviewJSON, _ assigned: [PreviewJSON]) -> String {
        hash(["template": before, "people": .array(assigned)])
    }

    private static func normalized(_ edit: PreviewJSON) -> PreviewJSON? {
        let required = ShiftTemplateField.allCases.map(\.rawValue)
        guard required.allSatisfy(edit.has), let name = edit["name"].text, (1 ... 80).contains(name.count),
              let start = edit["start"].text, let end = edit["end"].text, start != end,
              !edit["workdays"].items.isEmpty
        else { return nil }
        var value = edit
        if edit["paidHours"] == .null { value["paidHours"] = 8 }
        if edit["overtimeAfterHours"] == .null { value["overtimeAfterHours"] = 8 }
        return value
    }

    private static func people(_ assigned: [PreviewJSON]) -> [PreviewJSON] {
        let known: [PreviewJSON] = PreviewAttendanceSetup.people.filter { assigned.contains($0.id) }.map { person in
            [
                "employeeId": person.id, "name": .string(person.name), "startsOn": .string(PreviewClock.day(-7)),
                "endsOn": .null, "future": false, "leaveOverlap": false, "lockedPayroll": false,
            ]
        }
        let future: [PreviewJSON] = (1 ... 25).map { index in
            [
                "employeeId": .string(PreviewClock.id(8800 + index)), "name": .string("Future Sample \(index)"),
                "startsOn": .string(PreviewClock.day(7)), "endsOn": .null, "future": true,
                "leaveOverlap": false, "lockedPayroll": false,
            ]
        }
        return known + future
    }

    private static func preview(
        _ call: PreviewRequest, actor: String, before: PreviewJSON, assigned: [PreviewJSON], state: inout PreviewState
    ) -> PreviewReply {
        let edit = call.body["edit"]
        guard let after = normalized(edit), let rawOffset = call.body["offset"].double,
              rawOffset >= 0, rawOffset <= 2_147_483_625, rawOffset.rounded() == rawOffset,
              Int(rawOffset).isMultiple(of: 25), call.body.has("previousToken")
        else { return .refusal(400, "validation_error") }
        let offset = Int(rawOffset), rows = people(assigned), target = rows.count
        let requestHash = hash(edit), revision = revision(before, assigned)
        let token = "12345." + hash([
            "actor": .string(actor),
            "request": .string(requestHash),
            "revision": .string(revision),
        ])
        let reviewKey = "shiftTemplateReview-\(actor)"
        let fields = ShiftTemplateField.allCases.map(\.rawValue).filter { before[$0] != after[$0] }
        guard !fields.isEmpty else { return .refusal(409, "conflict", "There are no changes.") }
        let expires: PreviewJSON
        if offset == 0 {
            guard call.body["previousToken"] == .null else { return .refusal(400, "validation_error") }
            expires = .string(PreviewClock.instant(1))
            state.tables[reviewKey] = [
                [
                    "token": .string(token),
                    "requestHash": .string(requestHash),
                    "expiresAt": expires,
                ],
            ]
        } else {
            guard let reviewed = state.tables[reviewKey]?.first, reviewed["token"].text == token,
                  call.body["previousToken"].text == token, offset < target
            else { return .refusal(409, "conflict", "Preview the changes again.") }
            expires = reviewed["expiresAt"]
        }
        let total = PreviewJSON.number(Double(target))
        let answer: PreviewJSON = [
            "shiftId": .string(shiftID), "token": .string(token), "requestHash": .string(requestHash),
            "revision": .string(revision), "expiresAt": expires, "canApply": true, "reason": .null,
            "nextOffset": offset + 25 < target ? .number(Double(offset + 25)) : .null,
            "before": before, "after": after, "fields": .array(fields.map(PreviewJSON.string)),
            "changedDays": fields.contains("workdays") ? after["workdays"] : [],
            "summary": [
                "targetCount": total, "affectedCount": total, "futureCount": 25,
                "payrollAssignmentCount": 0, "overrideCount": 0, "leaveOverlapCount": 0,
                "lockedPayrollCount": 0, "confirmCount": total, "oneDayLockedCount": 0,
                "companyDayLocked": false,
            ],
            "people": .array(Array(rows.dropFirst(offset).prefix(25))),
        ]
        return .success(answer)
    }

    private static func apply(
        _ call: PreviewRequest, actor: String, before: PreviewJSON, assigned: [PreviewJSON], state: inout PreviewState
    ) -> PreviewReply {
        guard let key = call.key, UUID(uuidString: key) != nil else { return .refusal(400, "validation_error") }
        let receiptKey = "shiftTemplateReceipt-\(actor)-\(key.lowercased())"
        if let saved = state.tables[receiptKey]?.first {
            guard saved["body"] == call.body else { return .refusal(409, "idempotency_conflict") }
            return .success(saved["receipt"])
        }
        let edit = call.body["edit"], requestHash = hash(edit)
        let token = "12345." + hash([
            "actor": .string(actor), "request": .string(requestHash),
            "revision": .string(revision(before, assigned)),
        ])
        let target = Double(people(assigned).count)
        guard let after = normalized(edit), let reviewed = state.tables["shiftTemplateReview-\(actor)"]?.first,
              reviewed["token"].text == token, call.body["token"].text == token,
              call.body["requestHash"].text == requestHash, call.body["confirmCount"].double == target
        else { return .refusal(409, "conflict", "Preview the changes again.") }
        state.tables["shiftTemplate"] = [after]
        let receipt: PreviewJSON = [
            "version": 4,
            "action": "update",
            "outcome": "committed",
            "shiftId": .string(shiftID),
            "operationId": .string(key.lowercased()),
            "requestHash": .string(requestHash),
            "targetCount": .number(target),
            "affectedCount": .number(target),
            "startsOn": .string(PreviewClock.day(0)),
            "committedAt": .string(PreviewClock.now),
        ]
        state.tables[receiptKey] = [["body": call.body, "receipt": receipt]]
        return .success(receipt)
    }
}
#endif
