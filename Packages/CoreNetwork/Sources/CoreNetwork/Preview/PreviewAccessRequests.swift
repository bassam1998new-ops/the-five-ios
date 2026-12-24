#if DEBUG
import Foundation

/// The person's own section requests, with the refusals the server makes.
enum PreviewAccessRequests {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/access-requests"), let person = call.person else { return nil }
        switch (call.method, pieces) {
        case ("GET", ["pending"]): return list(person, state)
        case ("POST", []): return create(call, person, &state)
        default: return nil
        }
    }

    private static func mine(_ person: PreviewPerson, _ state: PreviewState) -> [PreviewJSON] {
        (state.tables["accessRequests"] ?? []).filter { $0["owner"].text == person.rawValue }
    }

    private static func list(_ person: PreviewPerson, _ state: PreviewState) -> PreviewReply {
        let keys = ["id", "section", "status", "note", "createdAt", "grantorCount"]
        let items: [PreviewJSON] = mine(person, state).map { row in
            .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, row[$0]) }))
        }
        return .success(["requests": .array(items)])
    }

    private static func create(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        let section = call.body["section"].text ?? ""
        let note = call.body["note"].text
        guard PreviewPerson.everySection.contains(section), (note?.utf16.count ?? 0) <= 140 else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        if PreviewPeople.reach(section, person, state) != "none" {
            return .refusal(409, "conflict", "You can already open this section.")
        }
        if mine(person, state).contains(where: { $0["section"].text == section }) {
            return .refusal(409, "conflict", "A request for this is already waiting.")
        }
        let id = PreviewClock.id(800 + (state.tables["accessRequests"]?.count ?? 0))
        state.tables["accessRequests", default: []].append([
            "owner": .string(person.rawValue), "id": .string(id), "section": .string(section), "status": "pending",
            "note": note.map(PreviewJSON.string) ?? .null, "createdAt": .string(PreviewClock.now),
            "grantorCount": 1,
        ])
        return .success(["id": .string(id), "section": .string(section), "status": "pending", "grantorCount": 1])
    }
}
#endif
