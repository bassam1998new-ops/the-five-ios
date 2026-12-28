#if DEBUG
import Foundation

/// Hiring behind the `hiring` feature, which the real server does not offer yet.
enum PreviewHiring {
    static let roleTable = "hiring.roles"
    static let candidateTable = "hiring.candidates"
    static let applicationTable = "hiring.applications"
    static let interviewTable = "hiring.interviews"
    static let linkTable = "hiring.links"

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("hiring"), let person = call.person,
              let pieces = call.pieces(after: "/v1/hiring"), let area = pieces.first
        else { return nil }
        let rest = Array(pieces.dropFirst())
        if area == "candidate-abilities", call.method == "GET", rest.isEmpty {
            return .success(["canAdd": .bool(PreviewHiringIntake.canAdd(person, state))])
        }
        let offerRead = area == "applications" && rest.count == 2 && call.method == "GET"
        if offerRead, rest[1] == "stage-events" {
            return PreviewHiringStageHistory.read(rest[0], call: call, person: person, state: &state)
        }
        if offerRead, ["offer-status", "offer-timeline"].contains(rest[1]) {
            return PreviewHiringOfferStatus.read(
                rest[0],
                timeline: rest[1] == "offer-timeline",
                person: person,
                state: &state
            )
        }
        let candidateIntake = area == "candidates" && call.method == "POST" && rest.isEmpty
        let candidateCV = area == "candidates" && rest.count >= 2 && rest[1] == "cv"
        guard candidateIntake || candidateCV || allowed(area, call.method, person, state) else {
            return .refusal(403, "forbidden", "Hiring authority required.")
        }
        switch area {
        case "roles" where call.method == "POST" && rest.count == 2 && rest[1] == "applications":
            return PreviewHiringRecord.add(call, rest[0], &state)
        case "applications" where rest.count == 2 && rest[1] == "scorecards":
            return PreviewHiringRecord.scorecards(call, rest[0], &state)
        case "scorecard-templates": return PreviewHiringRecord.templates(&state)
        case "roles": return PreviewHiringRoles.handle(call, rest, &state)
        case "candidates": return candidates(call, rest, person, &state)
        case "interviews": return PreviewHiringSchedule.interviews(call, rest, person, &state)
        case "links": return PreviewHiringSchedule.links(call, rest, &state)
        default: return nil
        }
    }

    static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    private static func allowed(
        _ area: String, _ method: String, _ person: PreviewPerson, _ state: PreviewState
    ) -> Bool {
        func wide(_ section: String) -> Bool {
            ["all", "team"].contains(reach(section, person, state))
        }
        switch area {
        case "roles": return wide("roles") || (method == "GET" && wide("candidates"))
        case "links": return wide("roles")
        case "interviews": return wide("calendar")
        // Moving a stage needs both the board and the people on it.
        case "candidates": return method == "GET" ? wide("candidates") || wide("pipeline")
            : wide("candidates") && wide("pipeline")
        case "applications": return method == "GET" ? wide("candidates") : wide("pipeline")
        case "scorecard-templates": return wide("candidates") || wide("pipeline")
        default: return false
        }
    }

    /// What the sample server lets a person change.
    static func may(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> Bool {
        reach(section, person, state) == "all"
    }

    static func notFound() -> PreviewReply {
        .refusal(404, "not_found", "This was not found.")
    }

    static func invalid(_ message: String = "Invalid request body.") -> PreviewReply {
        .refusal(400, "validation_error", message)
    }

    /// One page, cut as the server cuts it: 50 rows unless asked, never more than 100.
    static func list(_ name: String, _ rows: [PreviewJSON], _ call: PreviewRequest) -> PreviewReply {
        let limit = min(max(call.query["limit"].flatMap { Int($0) } ?? 50, 1), 100)
        let offset = max(call.query["offset"].flatMap { Int($0) } ?? 0, 0)
        let page = Array(rows.dropFirst(offset).prefix(limit))
        return .success([name: .array(page), "total": .number(Double(rows.count))])
    }

    static func matches(_ text: PreviewJSON, _ search: String?) -> Bool {
        guard let search, !search.isEmpty else { return true }
        return text.text?.localizedCaseInsensitiveContains(search) == true
    }

    private static func found(
        _ call: PreviewRequest, _ rows: [PreviewJSON], _ state: inout PreviewState
    ) -> [PreviewJSON] {
        let named = rows.filter { matches($0["name"], call.query["q"]) }
        let role = call.query["roleId"]
        let stage = call.query["stage"]
        guard role != nil || stage != nil else { return named }
        let wanted = state.rows(applicationTable, seed: PreviewHiringSeed.applications).filter {
            (role == nil || $0["roleId"].text == role) && (stage == nil || $0["stageKey"].text == stage)
        }
        return named.filter { row in wanted.contains { $0["candidateId"] == row["id"] } }
    }

    private static func candidateList(
        _ call: PreviewRequest, _ rows: [PreviewJSON], _ person: PreviewPerson, _ state: inout PreviewState,
        shown: (PreviewJSON) -> PreviewJSON
    ) -> PreviewReply {
        let archived = call.query["archived"] == "true"
        if archived, reach("archive", person, state) != "all" {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        let wanted = rows.filter { ($0["archivedAt"] != .null) == archived }
        return list("candidates", found(call, wanted, &state).map(shown), call)
    }

    private static func candidates(
        _ call: PreviewRequest, _ rest: [String], _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply? {
        let hidesPay = reach("payroll", person, state) != "all"
        let shown = { (row: PreviewJSON) -> PreviewJSON in
            var row = row
            if hidesPay {
                row["currentSalary"] = .null
                row["expectedSalary"] = .null
            }
            return row
        }
        let rows = state.rows(candidateTable, seed: PreviewHiringSeed.candidates)
        if call.method == "POST", rest.isEmpty {
            return PreviewHiringIntake.create(call, rows, person, &state)
        }
        if call.method == "GET", rest.isEmpty {
            return candidateList(call, rows, person, &state, shown: shown)
        }
        guard let id = rest.first, let candidate = rows.first(where: { $0["id"].text == id }) else {
            return notFound()
        }
        let applications = state.rows(applicationTable, seed: PreviewHiringSeed.applications)
        if call.method == "GET", rest.count == 1 {
            let own = applications.filter { $0["candidateId"].text == id }.map { row -> PreviewJSON in
                guard case var .object(fields) = row else { return row }
                fields["candidateId"] = nil
                fields["canScore"] = .bool(may("pipeline", person, state) && row["archivedAt"] == .null)
                return .object(fields)
            }
            return .success([
                "candidate": shown(candidate), "applications": .array(own),
                "canEdit": .bool(may("candidates", person, state)),
                "canArchive": .bool(may("archive", person, state)),
                "canEditPay": .bool(may("candidates", person, state) && !hidesPay),
            ])
        }
        if rest.count >= 2, rest[1] == "cv" {
            return PreviewHiringIntake.cv(call, rest, candidate, person, &state)
        }
        if PreviewHiringChanges.writes(call, rest) {
            return PreviewHiringChanges.handle(call, rest, candidate, person, &state)
        }
        if rest.count == 2, rest[1] == "notes" {
            return PreviewHiringRecord.notes(call, candidate, &state)
        }
        guard call.method == "POST", rest.count == 2, rest[1] == "stage" else { return nil }
        return move(call, candidate, applications, &state)
    }

    private static func move(
        _ call: PreviewRequest, _ candidate: PreviewJSON, _ applications: [PreviewJSON], _ state: inout PreviewState
    ) -> PreviewReply {
        let wanted = call.body["applicationId"].text
        guard let index = applications.firstIndex(where: {
            $0["candidateId"] == candidate["id"] && (wanted == nil || $0["id"].text == wanted)
        }) else { return notFound() }
        guard let stage = call.body["toStage"].text, (call.body["reason"].text?.count ?? 0) <= 500,
              call.body["notifyCandidate"] == false || call.body["notifyCandidate"] == true
        else {
            return invalid()
        }
        var application = applications[index]
        let from = application["stageKey"]
        guard candidate["archivedAt"] == .null, from.text != stage else {
            return .refusal(409, "conflict", "Invalid stage transition.")
        }
        application["stageKey"] = .string(stage)
        application["enteredStageAt"] = .string(PreviewClock.now)
        state.tables[applicationTable]?[index] = application
        return .success([
            "candidateId": candidate["id"], "applicationId": application["id"], "fromStage": from,
            "toStage": .string(stage), "enteredStageAt": application["enteredStageAt"],
        ])
    }
}
#endif
