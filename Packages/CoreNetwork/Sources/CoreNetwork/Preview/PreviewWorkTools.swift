#if DEBUG
import Foundation

/// Rules shared by the work tool sample areas.
enum PreviewWork {
    static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    static func isWide(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> Bool {
        ["all", "team"].contains(reach(section, person, state))
    }

    static var forbidden: PreviewReply {
        .refusal(403, "forbidden", "You do not have access to this.")
    }

    static var missing: PreviewReply {
        .refusal(404, "not_found", "This was not found.")
    }

    static var stale: PreviewReply {
        .refusal(409, "conflict", "Someone else changed this. Load it again.")
    }

    static var invalid: PreviewReply {
        .refusal(400, "validation_error", "Invalid request body.")
    }

    static func length(_ value: PreviewJSON, _ range: ClosedRange<Int>) -> Bool {
        value.text.map { range.contains($0.count) } ?? false
    }

    /// A version stamp that differs on every change.
    static func stamp(_ state: inout PreviewState) -> PreviewJSON {
        state.signIns += 1
        return .string("2030-01-01T00:00:00.\(state.signIns)Z")
    }

    static func newID(_ base: Int, _ state: inout PreviewState) -> PreviewJSON {
        state.signIns += 1
        return .string(PreviewClock.id(base + state.signIns))
    }

    /// Copies the fields the request named onto a row. A `null` empties one, a missing field keeps it.
    static func apply(_ body: PreviewJSON, _ keys: [String], to row: inout PreviewJSON) {
        for key in keys where body.has(key) {
            row[key] = body[key]
        }
    }
}
#endif
