#if DEBUG
import Foundation

/// Dina's routes with invented chats. They need the `dina` feature and a wide reach on `ai`.
///
/// A message containing `[cut]` gets an answer that breaks off and stays running on the server.
enum PreviewDina {
    private static let storageHost = "https://storage.example.invalid/preview-storage/"

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("dina"), let person = call.person,
              let pieces = call.pieces(after: "/v1/dina"), let area = pieces.first
        else { return nil }
        let reach = state.reachChanges[person]?["ai"] ?? person.reaches["ai"] ?? "none"
        guard ["all", "team"].contains(reach) else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        let rest = Array(pieces.dropFirst())
        switch area {
        case "stream": return stream(call, &state)
        case "runs": return cancel(call, rest, &state)
        case "conversations": return conversations(call, rest, &state)
        case "limits":
            // Usage is for who runs the company's settings.
            guard (state.reachChanges[person]?["settings"] ?? person.reaches["settings"]) == "all" else {
                return .refusal(403, "forbidden", "Only the owner and HR can see Dina usage.")
            }
            return .success(limits(state))
        case "memories": return memories(call, rest, person, &state)
        case "automations": return automations(call, rest, reach == "all", &state)
        case "artifacts": return files(rest, &state)
        default: return nil
        }
    }

    private static func stream(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard let prompt = call.body["prompt"].text, (1 ... 8000).contains(prompt.utf16.count) else {
            return .refusal(400, "validation_error", "Invalid request body.")
        }
        var chats = state.rows("dina.chats") { chatSeed() }
        let used = state.tables["dina.used", default: []].count
        let chat: String
        if let known = call.body["conversationId"].text {
            guard chats.contains(where: { $0["id"].text == known }) else {
                return .refusal(404, "not_found", "Conversation not found.")
            }
            chat = known
        } else {
            chat = PreviewClock.id(7100 + used)
            chats.insert(conversation(chat, String(prompt.prefix(80))), at: 0)
            state.tables["dina.chats"] = chats
        }
        state.tables["dina.used", default: []].append(.string(prompt))
        let run = PreviewClock.id(7500 + used)
        let answer = call.body["locale"].text == "ar"
            ? ["هذه **إجابة تجريبية**. ", "لا يتغير أي شيء بدون تأكيدك."]
            : ["This is a **sample answer**. ", "Nothing changes without your confirmation."]
        var frames = [frame("meta", ["runId": .string(run), "conversationId": .string(chat), "model": nil])]
        frames += answer.map { frame("delta", ["runId": .string(run), "text": .string($0)]) }
        if prompt.contains("[cut]") {
            state.tables["dina.running", default: []].append(.string(run))
        } else {
            frames.append(frame("done", [
                "runId": .string(run), "conversationId": .string(chat), "messageId": nil, "finishReason": "stop",
            ]))
        }
        return .file(Data(frames.joined().utf8), "text/event-stream; charset=utf-8")
    }

    private static func frame(_ name: String, _ data: PreviewJSON) -> String {
        let encoded = (try? JSONSerialization.data(withJSONObject: data.foundation)) ?? Data()
        return "event: \(name)\ndata: \(String(bytes: encoded, encoding: .utf8) ?? "")\n\n"
    }

    private static func cancel(_ call: PreviewRequest, _ rest: [String], _ state: inout PreviewState) -> PreviewReply {
        guard call.key != nil else { return .refusal(400, "validation_error", "Idempotency-Key is required.") }
        let run = rest.first ?? ""
        guard state.tables["dina.running", default: []].contains(.string(run)) else {
            return .refusal(404, "not_found", "Active run not found.")
        }
        state.tables["dina.running"]?.removeAll { $0 == .string(run) }
        return .success(["runId": .string(run), "cancelled": true])
    }

    private static func conversations(
        _ call: PreviewRequest, _ rest: [String], _ state: inout PreviewState
    ) -> PreviewReply {
        var chats = state.rows("dina.chats") { chatSeed() }
        guard let id = rest.first else { return .success(["conversations": .array(chats)]) }
        guard let chat = chats.first(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "Conversation not found.")
        }
        if call.method == "DELETE" {
            chats.removeAll { $0["id"].text == id }
            state.tables["dina.chats"] = chats
            return .success(["id": .string(id), "deleted": true])
        }
        let messages: [PreviewJSON] = id == PreviewClock.id(7001)
            ? [
                message(7011, "user", "How do I ask for leave?"),
                message(7012, "assistant", "Open **Leave** and choose *New request*."),
            ]
            : []
        return .success(["conversation": chat, "messages": .array(messages)])
    }

    private static func limits(_ state: PreviewState) -> PreviewJSON {
        let used = state.tables["dina.used", default: []].count
        let left = max(0, 20 - used)
        return [
            "day": .string(PreviewClock.day(0)), "period": .string(String(PreviewClock.day(0).prefix(7))),
            "dailyUsed": .number(Double(used)), "dailyLimit": 20, "dailyRemaining": .number(Double(left)),
            "monthlyCreditsUsed": 0, "monthlyCreditsLimit": nil, "monthlyCreditsRemaining": nil,
            "isDailyLimitReached": .bool(left == 0), "isMonthlyLimitReached": false,
        ]
    }

    private static func memories(
        _ call: PreviewRequest, _ rest: [String], _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        let personalTable = "dina.memories.personal.\(person.rawValue)"
        var rows = state.rows(personalTable) { [
            memory(7800 + person.number, "personal", "note", "Prefers short answers."),
        ] }
        let company = [memory(7202, "company", "policy", "The work week starts on Sunday.")]
        if call.method == "POST" {
            guard call.key != nil, let text = call.body["content"].text, (1 ... 2000).contains(text.utf16.count),
                  call.body["scope"].text == "personal"
            else { return .refusal(400, "validation_error", "Invalid request body.") }
            let sequence = state.tables["dina.memory.sequence", default: []].count
            var row = memory(7900 + sequence, "personal", call.body["kind"].text ?? "context", text)
            row["sensitivity"] = "summary"
            state.tables["dina.memory.sequence", default: []].append(.bool(true))
            state.tables[personalTable] = [row] + rows
            return .success(row)
        }
        if call.method == "DELETE", let id = rest.first {
            guard rows.contains(where: { $0["id"].text == id }) else {
                return .refusal(404, "not_found", "Personal memory not found.")
            }
            rows.removeAll { $0["id"].text == id }
            state.tables[personalTable] = rows
            return .success(["id": .string(id), "deleted": true])
        }
        switch call.query["scope"] ?? "all" {
        case "all": return .success(["memories": .array(rows + company)])
        case "personal": return .success(["memories": .array(rows)])
        case "company": return .success(["memories": .array(company)])
        default: return .refusal(400, "validation_error", "Invalid memory scope.")
        }
    }

    private static func automations(
        _ call: PreviewRequest, _ rest: [String], _ canManage: Bool, _ state: inout PreviewState
    ) -> PreviewReply {
        var rows = state.rows("dina.automations") {
            [
                automation(7401, "Sample weekly summary", "active", "schedule"),
                automation(7402, "Sample new joiner checklist", "paused", "event"),
            ]
        }
        guard call.method == "POST" else {
            let listed = rows.map { row in
                var row = row
                row["canPause"] = .bool(canManage && row["state"] == "active")
                return row
            }
            return .success(["automations": .array(listed), "canManage": .bool(canManage)])
        }
        guard canManage else { return .refusal(403, "forbidden", "Automation management authority is required.") }
        guard call.key != nil, let action = call.body["action"].text, ["pause", "resume", "run_now"].contains(action)
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        guard let index = rows.firstIndex(where: { $0["id"].text == rest.first }) else {
            return .refusal(404, "not_found", "Automation not found.")
        }
        guard action == "pause" else {
            return .refusal(409, "conflict", "Turn on and run automations on the website.")
        }
        rows[index]["state"] = "paused"
        state.tables["dina.automations"] = rows
        return .success(["id": rows[index]["id"], "action": .string(action), "state": "paused", "runId": nil])
    }

    private static func files(_ rest: [String], _ state: inout PreviewState) -> PreviewReply {
        let rows = state.rows("dina.files") {
            [
                file(7601, "Sample headcount.pdf", "accepted", created: PreviewClock.now),
                file(7602, "Sample scan.pdf", "quarantined", created: PreviewClock.instant(-7)),
            ]
        }
        guard let id = rest.first else { return .success(["artifacts": .array(rows)]) }
        guard let row = rows.first(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "Artifact not found.")
        }
        return .success([
            "id": .string(id), "downloadUrl": .string(storageHost + id + "/file.pdf?token=sample"),
            "expiresInSeconds": 300, "name": row["name"], "mimeType": row["mimeType"],
        ])
    }

    private static func chatSeed() -> [PreviewJSON] {
        [conversation(PreviewClock.id(7001), "Sample leave question")]
    }

    private static func conversation(_ id: String, _ title: String) -> PreviewJSON {
        [
            "id": .string(id), "title": .string(title),
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
    }

    private static func message(_ number: Int, _ role: String, _ text: String) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "role": .string(role), "content": .string(text),
            "createdAt": .string(PreviewClock.now),
        ]
    }

    private static func memory(_ number: Int, _ scope: String, _ kind: String, _ text: String) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "scope": .string(scope), "kind": .string(kind),
            "content": .string(text), "sensitivity": "normal", "expiresAt": .string(PreviewClock.instant(365)),
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
    }

    private static func automation(_ number: Int, _ name: String, _ status: String, _ trigger: String) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "name": .string(name), "workflowKey": "sample",
            "state": .string(status), "triggerKind": .string(trigger), "lastRunAt": .string(PreviewClock.instant(-7)),
            "lastRunStatus": "succeeded", "nextRunAt": nil, "ownerUserId": .string(PreviewClock.id(2)),
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
    }

    private static func file(_ number: Int, _ name: String, _ status: String, created: String) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(number)), "name": .string(name), "mimeType": "application/pdf",
            "byteSize": .number(Double(Data("%PDF-1.4\n% Sample file file.pdf\n".utf8).count)),
            "mediaKind": "pdf", "state": .string(status), "runId": nil,
            "createdAt": .string(created),
        ]
    }
}
#endif
