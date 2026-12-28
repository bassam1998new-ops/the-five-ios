#if DEBUG
import Foundation

/// The record kept on a candidate: notes, scorecards and the roles they are on.
enum PreviewHiringRecord {
    private static let noteTable = "hiring.notes"
    private static let scorecardTable = "hiring.scorecards"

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

    /// `GET` and `POST /v1/hiring/applications/:id/scorecards`.
    static func scorecards(_ call: PreviewRequest, _ id: String, _ state: inout PreviewState) -> PreviewReply {
        let applications = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
        guard applications.contains(where: { $0["id"].text == id }) else { return PreviewHiring.notFound() }
        var all = state.rows(scorecardTable, seed: seedScorecards)
        if call.method == "GET" {
            let own = all.filter { $0["applicationId"].text == id }.map { row -> PreviewJSON in
                guard case var .object(fields) = row else { return row }
                fields["applicationId"] = nil
                return .object(fields)
            }
            return .success(["scorecards": .array(own)])
        }
        let candidateRows = state.rows(PreviewHiring.candidateTable, seed: PreviewHiringSeed.candidates)
        guard let person = call.person, PreviewHiring.may("pipeline", person, state),
              let app = applications.first(where: { $0["id"].text == id }), app["archivedAt"] == .null,
              candidateRows.contains(where: { $0["id"] == app["candidateId"] && $0["archivedAt"] == .null })
        else { return .refusal(403, "forbidden") }
        guard let template = allTemplates.first(where: { $0["id"] == call.body["templateId"] }) else {
            return .refusal(409, "conflict", "The interview template is unavailable. Reload and try again.")
        }
        let keys = Set(template["competencies"].items.compactMap { $0["key"].text })
        guard case let .array(marks) = call.body["ratings"], !marks.isEmpty,
              Set(marks.compactMap { $0["competency"].text }).count == marks.count,
              marks.allSatisfy({ mark in
                  guard let key = mark["competency"].text, let score = mark["score"].double else { return false }
                  return keys.contains(key) && (1 ... 5).contains(score)
              })
        else {
            return PreviewHiring.invalid("Score at least one competency")
        }
        let ratings = marks.map { mark -> PreviewJSON in
            var mark = mark
            if let wording = template["competencies"].items.first(where: { $0["key"] == mark["competency"] }) {
                mark["label"] = wording["label"]
                mark["labelAr"] = wording["labelAr"]
            }
            return mark
        }
        let scores = marks.compactMap { mark -> Double? in
            guard case let .number(score) = mark["score"] else { return nil }
            return score
        }
        let cardID = PreviewClock.id(7710 + all.count)
        all.append([
            "id": .string(cardID), "applicationId": .string(id), "mine": true,
            "overall": .number(scores.reduce(0, +) / Double(scores.count)),
            "recommendation": call.body["recommendation"], "createdAt": .string(PreviewClock.now),
            "ratings": .array(ratings),
        ])
        state.tables[scorecardTable] = all
        return .created(["id": .string(cardID)])
    }

    /// `GET /v1/hiring/scorecard-templates`.
    static func templates(_: inout PreviewState) -> PreviewReply {
        .success(["templates": .array(allTemplates)])
    }

    private static var allTemplates: [PreviewJSON] {
        let technical: PreviewJSON = [
            "id": .string(PreviewClock.id(7802)), "name": "Sample technical interview",
            "competencies": [
                ["key": "communication", "label": "Technical communication", "labelAr": "التواصل التقني"],
                ["key": "problem_solving", "label": "Problem solving", "labelAr": "حل المشكلات"],
            ],
        ]
        return [template, technical]
    }

    private static var template: PreviewJSON {
        [
            "id": .string(PreviewClock.id(7801)), "name": "Sample interview",
            "competencies": [
                ["key": "communication", "label": "Communication", "labelAr": "التواصل"],
                ["key": "experience", "label": "Experience", "labelAr": "الخبرة"],
            ],
        ]
    }

    private static func seedScorecards() -> [PreviewJSON] {
        let rating: PreviewJSON = [
            "competency": "communication", "score": 4, "note": "Clear and prepared.",
            "label": "Communication", "labelAr": "التواصل",
        ]
        let card: PreviewJSON = [
            "id": .string(PreviewClock.id(7701)), "applicationId": .string(PreviewClock.id(7201)), "mine": false,
            "overall": 4, "recommendation": "yes", "createdAt": .string(PreviewClock.instant(-2)),
            "ratings": [rating],
        ]
        return [card]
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
