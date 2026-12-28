#if DEBUG
import Foundation

/// Editing, archiving and restoring a candidate, refused to whoever the flags say no to.
enum PreviewHiringChanges {
    static func writes(_ call: PreviewRequest, _ rest: [String]) -> Bool {
        (call.method == "PATCH" && rest.count == 1)
            || (call.method == "POST" && rest.count == 2 && ["archive", "restore"].contains(rest[1]))
    }

    static func handle(
        _ call: PreviewRequest, _ rest: [String], _ candidate: PreviewJSON, _ person: PreviewPerson,
        _ state: inout PreviewState
    ) -> PreviewReply {
        guard case var .object(fields) = candidate else { return PreviewHiring.notFound() }
        if call.method == "PATCH" {
            guard PreviewHiring.may("candidates", person, state) else { return denied() }
            guard case let .object(changes) = call.body, !changes.isEmpty, changes["name"]?.text != "" else {
                return PreviewHiring.invalid("Name is required")
            }
            let changesPay = changes["currentSalary"] != nil || changes["expectedSalary"] != nil
            if changesPay, !PreviewHiring.may("payroll", person, state) {
                return denied()
            }
            for (key, value) in changes {
                fields[key == "experience" ? "exp" : key] = value == .string("") ? .null : value
            }
        } else {
            guard PreviewHiring.may("archive", person, state) else { return denied() }
            let isArchived = fields["archivedAt"] != .null
            if isArchived != (rest[1] == "archive") {
                fields["archivedAt"] = isArchived ? .null : .string(PreviewClock.now)
            }
        }
        fields["updatedAt"] = .string(PreviewClock.now)
        var all = state.rows(PreviewHiring.candidateTable, seed: PreviewHiringSeed.candidates)
        if let index = all.firstIndex(where: { $0["id"] == candidate["id"] }) {
            all[index] = .object(fields)
            state.tables[PreviewHiring.candidateTable] = all
        }
        return .success(["id": candidate["id"]])
    }

    private static func denied() -> PreviewReply {
        .refusal(403, "forbidden", "You do not have permission to change this candidate.")
    }
}
#endif
