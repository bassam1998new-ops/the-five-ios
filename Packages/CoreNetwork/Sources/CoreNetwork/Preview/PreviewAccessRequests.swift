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
        case ("GET", ["waiting"]): return waiting(person, &state)
        case ("POST", _) where pieces.count == 2 && pieces[1] == "decision":
            return decide(call, pieces[0], person, &state)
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

    private static let waitingTable = "accessWaiting"

    private static func waitingRows(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows(waitingTable) {
            [
                waitingRow(1, "Mona Sample", "reports", reason: "I prepare the monthly figures.", here: true),
                waitingRow(2, "Youssef Example", "finance", reason: nil, here: false),
            ]
        }
    }

    private static func waitingRow(
        _ number: Int, _ name: String, _ section: String, reason: String?, here: Bool
    ) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(850 + number)), "requesterName": .string(name), "section": .string(section),
            "reason": reason.map(PreviewJSON.string) ?? .null, "createdAt": .string(PreviewClock.instant(-number)),
            "canDecideHere": .bool(here),
        ]
    }

    private static func decides(_ person: PreviewPerson, _ state: PreviewState) -> Bool {
        PreviewPeople.reach("settings", person, state) != "none"
    }

    private static func waiting(_ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        guard decides(person, state) else { return .refusal(403, "forbidden", "You do not have access to this.") }
        return .success(["requests": .array(waitingRows(&state))])
    }

    private static func decide(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard decides(person, state) else { return .refusal(403, "forbidden", "You do not have access to this.") }
        var rows = waitingRows(&state)
        guard let index = rows.firstIndex(where: { $0["id"].text == id }) else {
            return .refusal(409, "conflict", "This request was already decided.")
        }
        guard rows[index]["canDecideHere"] == true else {
            return .refusal(409, "conflict", "Decide this request on the website.")
        }
        guard let decision = call.body["decision"].text, ["approve", "decline"].contains(decision) else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        rows.remove(at: index)
        state.tables[waitingTable] = rows
        return .success(["id": .string(id), "status": .string(decision == "approve" ? "approved" : "declined")])
    }
}
#endif
