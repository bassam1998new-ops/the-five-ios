#if DEBUG
import Foundation

enum PreviewNotifications {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person else { return nil }
        switch (call.method, call.path) {
        case ("GET", "/v1/notifications"): return list(call, person, &state)
        case ("POST", "/v1/notifications/read"): return read(call, person, &state)
        default: return nil
        }
    }

    private static func rows(_ person: PreviewPerson, _ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("notifications-\(person.rawValue)") {
            [
                item(1, days: 0, title: "Your leave request was approved", link: "/leave-mine?request=1"),
                item(2, days: 0, title: "Your payslip is ready", link: "/payslips-mine"),
                item(3, days: -1, title: "A document needs you", link: "/documents-mine?request=1"),
                item(4, days: -5, title: "Team meeting moved", link: "/meetings"),
                item(5, days: -9, title: "Welcome to Sample Company", link: nil, read: true),
            ]
        }
    }

    private static func item(
        _ number: Int, days: Int, title: String, link: String?, read: Bool = false
    ) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(600 + number)), "type": "info", "title": .string(title),
            "body": "Sample update.", "readAt": read ? .string(PreviewClock.instant(days)) : nil,
            "createdAt": .string(PreviewClock.instant(days)), "targetId": nil,
            "targetSection": link.map(PreviewJSON.string) ?? nil,
        ]
    }

    /// Only synthetic bell cards, in the same recipient table as its normal five sample notices.
    static func append(to person: PreviewPerson, title: String, link: String, state: inout PreviewState) {
        var all = rows(person, &state)
        all.insert([
            "id": .string(UUID().uuidString.lowercased()), "type": "operational", "title": .string(title),
            "body": nil, "readAt": nil, "createdAt": .string(PreviewClock.now),
            "targetId": nil, "targetSection": .string(link),
        ], at: 0)
        state.tables["notifications-\(person.rawValue)"] = all
    }

    private static func list(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        let filter = call.query["filter"] ?? "all"
        guard ["all", "unread"].contains(filter) else {
            return .refusal(400, "validation_error", "Must be 'all' or 'unread'.")
        }
        let all = rows(person, &state)
        let unread = all.filter { $0["readAt"] == .null }
        return .success([
            "items": .array(filter == "unread" ? unread : all), "unreadCount": .number(Double(unread.count)),
        ])
    }

    private static func read(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        var all = rows(person, &state)
        let id = call.body["id"].text
        guard id != nil || call.body["all"] == .bool(true) else {
            return .refusal(400, "validation_error", "Invalid request body.")
        }
        var updated = 0
        for index in all.indices where all[index]["readAt"] == .null && (id == nil || all[index]["id"].text == id) {
            all[index]["readAt"] = .string(PreviewClock.now)
            updated += 1
        }
        state.tables["notifications-\(person.rawValue)"] = all
        let unread = all.filter { $0["readAt"] == .null }.count
        return .success(["updatedCount": .number(Double(updated)), "unreadCount": .number(Double(unread))])
    }
}
#endif
