#if DEBUG
import Foundation

enum PreviewProjectMembers {
    private static let table = "projects.members"

    static func list(_ project: String?, _ state: inout PreviewState) -> [PreviewJSON] {
        state.rows(table) { seed() }.filter { $0["project"].text == project }
    }

    static func add(_ call: PreviewRequest, _ project: String, _ state: inout PreviewState) -> PreviewReply {
        guard let employee = call.body["employeeId"].text else { return PreviewWork.invalid }
        guard !list(project, &state).contains(where: { $0["employeeId"].text == employee }) else {
            return .refusal(409, "conflict", "That person is already on this project.")
        }
        let id = PreviewWork.newID(7350, &state)
        state.tables[table, default: []].append(member(id, project, employee, role: call.body["role"]))
        return .created(["id": id])
    }

    static func remove(_ id: String, _ project: String, _ state: inout PreviewState) -> PreviewReply {
        guard list(project, &state).contains(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "That person is not on this project.")
        }
        state.tables[table]?.removeAll { $0["id"].text == id }
        return .success(["id": .string(id), "removed": true])
    }

    private static func member(
        _ id: PreviewJSON, _ project: String, _ employee: String, role: PreviewJSON, startDay: PreviewJSON = .null
    ) -> PreviewJSON {
        [
            "id": id, "project": .string(project), "employeeId": .string(employee), "role": role,
            "startDate": startDay, "endDate": nil,
        ]
    }

    private static func seed() -> [PreviewJSON] {
        let first = member(
            .string(PreviewClock.id(7301)), PreviewClock.id(7201), PreviewClock.id(201), role: "Sample coordinator",
            startDay: .string(PreviewClock.day(-20))
        )
        return [first]
    }
}
#endif
