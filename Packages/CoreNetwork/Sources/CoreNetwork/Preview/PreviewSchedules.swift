#if DEBUG
import Foundation

/// One sample shift and the company week, previewed before they change.
enum PreviewSchedules {
    private static let shiftID = PreviewClock.id(8501)
    private static let weekDays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    /// The sample shift starts with one person on it.
    private static func onShift(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("shiftPeople") { [PreviewAttendanceSetup.people[0].id] }
    }

    static func shift(
        _ call: PreviewRequest, _ pieces: [String], _ state: inout PreviewState
    ) -> PreviewReply? {
        let assigned = onShift(&state)
        if call.method == "GET", pieces.isEmpty {
            return shiftList(assigned: assigned, state: &state)
        }
        guard pieces.count == 2, pieces[0] == shiftID else { return .refusal(404, "not_found", "This was not found.") }
        if call.method == "GET", pieces[1] == "people" {
            let rows: [PreviewJSON] = PreviewAttendanceSetup.people.map { person in
                [
                    "employeeId": person.id, "name": .string(person.name),
                    "assigned": .bool(assigned.contains(person.id)),
                ]
            }
            return .success(["shiftId": .string(shiftID), "people": .array(rows)])
        }
        if ["template", "template-preview"].contains(pieces[1]) {
            return PreviewShiftTemplate.handle(call, pieces[1], assigned: assigned, state: &state)
        }
        let picked = call.body["employeeIds"].items
        guard call.method == "POST", !picked.isEmpty else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        switch pieces[1] {
        case "assignment-preview":
            let rows: [PreviewJSON] = PreviewAttendanceSetup.people.filter { picked.contains($0.id) }.map { person in
                ["employeeId": person.id, "name": .string(person.name), "changed": .bool(!assigned.contains(person.id))]
            }
            var preview = previewAnswer(people: rows, reason: nil)
            preview["shiftId"] = .string(shiftID)
            preview["summary"] = [
                "targetCount": .number(Double(picked.count)), "affectedCount": .number(Double(picked.count)),
                "customCount": 1, "unknownAfterCount": 0, "missingHoursCount": 0, "leaveOverlapCount": 0,
                "lockedPayrollCount": 0, "supersededFutureCount": 0, "restorationReviewCount": 0,
            ]
            return .success(preview)
        case "assignment":
            guard call.body["token"].text == "preview-token", call.body["customCount"].double == 1 else {
                return .refusal(409, "conflict", "Something changed. Preview it again.")
            }
            state.tables["shiftPeople"] = assigned + picked.filter { !assigned.contains($0) }
            return .success(["shiftId": .string(shiftID)])
        default: return nil
        }
    }

    private static func shiftList(assigned: [PreviewJSON], state: inout PreviewState) -> PreviewReply {
        let template = PreviewShiftTemplate.current(&state)
        let days = template["workdays"].items.compactMap { value in
            value.double.flatMap { index in
                weekDays.indices.contains(Int(index)) ? PreviewJSON.string(weekDays[Int(index)]) : nil
            }
        }
        let morning: PreviewJSON = [
            "id": .string(shiftID), "name": template["name"], "start": template["start"], "end": template["end"],
            "days": .array(days), "assigned": .number(Double(assigned.count)),
        ]
        return .success(["shifts": .array([morning])])
    }

    private static func previewAnswer(people: [PreviewJSON], reason: String?) -> PreviewJSON {
        [
            "canApply": .bool(reason == nil), "reason": reason.map(PreviewJSON.string) ?? .null,
            "token": "preview-token", "requestHash": "preview-hash", "expiresAt": .string(PreviewClock.instant(1)),
            "people": .array(people),
        ]
    }

    private static func storedWeek(_ state: inout PreviewState) -> PreviewJSON {
        let fresh: [String: PreviewJSON] = Dictionary(uniqueKeysWithValues: weekDays.map { day in
            (day, .string(["fri", "sat"].contains(day) ? "off" : "working"))
        })
        return state.rows("week") { [.object(fresh)] }[0]
    }

    static func week(
        _ call: PreviewRequest, _ pieces: [String], _ state: inout PreviewState
    ) -> PreviewReply? {
        let week = storedWeek(&state)
        if call.method == "GET", pieces.isEmpty {
            let coming: [PreviewJSON] = (1 ... 3).map { offset in
                [
                    "date": .string(PreviewClock.day(offset)), "state": "working", "working": 28, "off": 1,
                    "onLeave": 1, "notStarted": 0, "ended": 0,
                ]
            }
            return .success(["week": week, "preview": .array(coming)])
        }
        let wanted = call.body["week"]
        guard call.method == "POST", weekDays.allSatisfy({ wanted[$0].text != nil }) else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        if pieces == ["preview"] {
            // A company larger than the 25 names the server sends back.
            let rows: [PreviewJSON] = (1 ... 25).map { number in
                [
                    "employeeId": .string(PreviewClock.id(8600 + number)),
                    "name": .string("Sample Person \(number)"), "changed": true,
                ]
            }
            let reason = weekDays.allSatisfy { wanted[$0].text == "inherits" } ? "no_changes" : nil
            var preview = previewAnswer(people: rows, reason: reason)
            preview["week"] = wanted
            preview["summary"] = [
                "targetCount": 30, "affectedCount": 30, "customCount": 0, "protectedCount": 0, "unknownCount": 0,
                "missingHoursCount": 0, "leaveOverlapCount": 2, "lockedPayrollCount": 0, "identityReviewCount": 0,
            ]
            return .success(preview)
        }
        guard pieces.isEmpty, call.body["token"].text == "preview-token" else {
            return .refusal(409, "conflict", "Something changed. Preview it again.")
        }
        state.tables["week"] = [wanted]
        return .success(["week": wanted])
    }
}
#endif
