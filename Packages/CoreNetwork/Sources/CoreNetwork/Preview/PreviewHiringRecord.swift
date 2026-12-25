#if DEBUG
import Foundation

/// The record kept on a candidate: notes, scorecards and the roles they are on.
enum PreviewHiringRecord {
    private static let noteTable = "hiring.notes"

    static func notes(_ call: PreviewRequest, _ candidate: PreviewJSON, _ state: inout PreviewState) -> PreviewReply {
        var all = state.rows(noteTable, seed: seedNotes)
        if call.method == "GET" {
            let own = all.filter { $0["candidateId"] == candidate["id"] }.map { row -> PreviewJSON in
                guard case var .object(fields) = row else { return row }
                fields["candidateId"] = nil
                return .object(fields)
            }
            return .success(["notes": .array(own)])
        }
        let text = call.body["body"].text ?? ""
        guard (1 ... 5000).contains(text.utf16.count) else { return PreviewHiring.invalid() }
        let id = PreviewClock.id(7610 + all.count)
        all.insert([
            "id": .string(id), "candidateId": candidate["id"], "body": .string(text),
            "visibility": call.body["visibility"], "mine": true, "createdAt": .string(PreviewClock.now),
        ], at: 0)
        state.tables[noteTable] = all
        return .created(["id": .string(id)])
    }

    /// `POST /v1/hiring/roles/:id/applications`.
    static func add(_ call: PreviewRequest, _ roleID: String, _ state: inout PreviewState) -> PreviewReply {
        let roles = state.rows(PreviewHiring.roleTable, seed: PreviewHiringSeed.roles)
        let candidates = state.rows(PreviewHiring.candidateTable, seed: PreviewHiringSeed.candidates)
        guard roles.contains(where: { $0["id"].text == roleID }),
              let candidate = candidates.first(where: { $0["id"] == call.body["candidateId"] })
        else { return PreviewHiring.notFound() }
        var all = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
        guard !all.contains(where: { $0["candidateId"] == candidate["id"] && $0["roleId"].text == roleID }) else {
            return .refusal(409, "conflict", "This candidate is already on this role.")
        }
        let id = PreviewClock.id(7500 + all.count)
        all.append([
            "id": .string(id), "candidateId": candidate["id"], "roleId": .string(roleID), "stageKey": "applied",
            "matchScore": nil, "sourceChannel": nil, "enteredStageAt": .string(PreviewClock.now),
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now), "archivedAt": nil,
            "via": nil, "hiringLinkId": nil,
        ])
        state.tables[PreviewHiring.applicationTable] = all
        return .success(["id": .string(id)])
    }

    /// `GET /v1/hiring/applications/:id/scorecards`.
    static func scorecards(_ id: String, _ state: inout PreviewState) -> PreviewReply {
        let all = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
        guard all.contains(where: { $0["id"].text == id }) else { return PreviewHiring.notFound() }
        guard id == PreviewClock.id(7201) else { return .success(["scorecards": []]) }
        let rating: PreviewJSON = [
            "competency": "communication", "score": 4, "note": "Clear and prepared.",
            "label": "Communication", "labelAr": "التواصل",
        ]
        let card: PreviewJSON = [
            "id": .string(PreviewClock.id(7701)), "mine": false, "overall": 4, "recommendation": "yes",
            "createdAt": .string(PreviewClock.instant(-2)), "ratings": [rating],
        ]
        return .success(["scorecards": [card]])
    }

    private static func seedNotes() -> [PreviewJSON] {
        let note: PreviewJSON = [
            "id": .string(PreviewClock.id(7601)), "candidateId": .string(PreviewClock.id(7101)),
            "body": "Asked to be called after work hours.", "visibility": "team", "mine": false,
            "createdAt": .string(PreviewClock.instant(-3)),
        ]
        return [note]
    }
}
#endif
