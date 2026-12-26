#if DEBUG
import Foundation

/// Invented matches, filtered by what the person may open.
enum PreviewSearch {
    private static let sections = [
        "people": "people", "tasks": "tasks", "projects": "projects", "documents": "documents", "support": "home",
    ]

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard call.method == "GET", call.path == "/v1/search", let person = call.person else { return nil }
        let text = call.query["q"] ?? ""
        guard (2 ... 100).contains(text.utf16.count) else {
            return .refusal(400, "validation_error", "Type at least two characters.")
        }
        let asked = call.query["kinds"].map { $0.split(separator: ",").map(String.init) } ?? Array(sections.keys)
        let kinds = ["people", "tasks", "projects", "documents", "support"].filter { kind in
            asked.contains(kind) && PreviewPeople.reach(sections[kind] ?? "", person, state) != "none"
        }
        let limit = Int(call.query["limit"] ?? "") ?? 20
        let matches = rows(&state).filter { row in
            kinds.contains(row["kind"].text ?? "") && row["title"].text?.localizedCaseInsensitiveContains(text) == true
        }
        return .success([
            "query": .string(text), "kinds": .array(kinds.map(PreviewJSON.string)),
            "results": .array(Array(matches.prefix(limit))),
        ])
    }

    private static func rows(_ state: inout PreviewState) -> [PreviewJSON] {
        let people = PreviewPeople.rows(&state).map { row in
            hit("people", row["id"].text ?? "", row["name"].text ?? "", row["title"].text)
        }
        return people + [
            hit("tasks", PreviewClock.id(951), "Sample onboarding task", "Due this week"),
            hit("projects", PreviewClock.id(952), "Sample office project", "Active"),
            hit("documents", PreviewClock.id(953), "Sample contract", nil),
            hit("support", PreviewClock.id(954), "Sample help ticket", "Open"),
        ]
    }

    private static func hit(_ kind: String, _ id: String, _ title: String, _ subtitle: String?) -> PreviewJSON {
        [
            "kind": .string(kind), "id": .string(id), "title": .string(title),
            "subtitle": subtitle.map(PreviewJSON.string) ?? .null, "route": .string("/\(kind)/\(id)"),
        ]
    }
}
#endif
