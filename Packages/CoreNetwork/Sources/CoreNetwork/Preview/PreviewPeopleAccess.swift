#if DEBUG
import Foundation

/// The sign-in state and invitations of the invented staff.
enum PreviewPeopleAccess {
    private static let table = "people.signIn"

    static func signIn(_ id: String, _ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        guard PreviewPeople.canEdit(person, state) else { return PreviewPeople.denied() }
        guard PreviewPeople.rows(&state).contains(where: { $0["id"].text == id }) else { return PreviewWork.missing }
        let status = status(id, state)
        let canInvite = id != person.employeeID && status != "connected"
        return .success([
            "orgId": .string(PreviewClock.id(1)), "employeeId": .string(id), "status": .string(status),
            "can": ["invite": .bool(canInvite), "resetSignIn": .bool(status == "connected"), "removeAccess": false],
        ])
    }

    static func invite(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard PreviewPeople.canEdit(person, state), id != person.employeeID else { return PreviewPeople.denied() }
        guard PreviewPeople.rows(&state).contains(where: { $0["id"].text == id }) else { return PreviewWork.missing }
        guard status(id, state) != "connected" else {
            return .refusal(409, "conflict", "This person can already sign in.")
        }
        var rows = state.rows(table) { [] }
        rows.removeAll { $0["id"].text == id }
        rows.append(["id": .string(id), "status": "invited_pending"])
        state.tables[table] = rows
        var data: [String: PreviewJSON] = ["orgId": .string(PreviewClock.id(1))]
        if call.body["send"].text == "email" {
            data["email"] = "sent"
        } else {
            data["link"] = "https://example.invalid/invite/sample"
        }
        return .success(.object(data))
    }

    /// The people who can be signed in as in the sample have a login already.
    private static func status(_ id: String, _ state: PreviewState) -> String {
        if let changed = state.tables[table]?.first(where: { $0["id"].text == id })?["status"].text {
            return changed
        }
        let linked: [PreviewPerson] = [.employee, .owner, .lead, .terms]
        return linked.contains { $0.employeeID == id } ? "connected" : "not_invited"
    }
}
#endif
