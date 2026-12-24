#if DEBUG
import Foundation

/// Documents, uploads and storage links. They need the `documents` and `uploads` features, because
/// the real server does not offer them yet.
enum PreviewDocuments {
    private static let storageHost = "https://storage.example.invalid/preview-storage/"

    @Sendable
    static func storage(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/preview-storage") else { return nil }
        guard call.token == nil, let name = pieces.last else { return .refusal(403, "forbidden") }
        if call.method == "PUT" {
            state.tables["uploaded", default: []].append(.string(pieces.joined(separator: "/")))
            return .success([:])
        }
        return .file(Data("%PDF-1.4\n% Sample file \(name)\n".utf8), "application/pdf")
    }

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person else { return nil }
        if call.path == "/v1/uploads/sign", state.features.contains("uploads") {
            return sign(call, &state)
        }
        guard state.features.contains("documents"), let pieces = call.pieces(after: "/v1/documents") else {
            return nil
        }
        let rows = state.rows("documents") { seed() }
        switch (call.method, pieces.count) {
        case ("GET", 0): return list(call, person, rows, state)
        case ("POST", 0): return register(call, person, rows, &state)
        case ("GET", 2) where pieces[1] == "download": return download(pieces[0], person, rows, state)
        default: return nil
        }
    }

    /// Names for the documents list, for someone who may open People.
    @Sendable
    static func ownerNames(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard call.path == "/v1/people", call.method == "GET", state.features.contains("people"),
              let person = call.person
        else { return nil }
        guard ["all", "team"].contains(reach("people", person, state)) else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        let people = [(201, "Mona Sample"), (202, "Omar Sample")].map { number, name -> PreviewJSON in
            [
                "id": .string(PreviewClock.id(number)), "personId": .string(PreviewClock.id(number + 200)),
                "name": .string(name), "title": nil, "department": nil, "branch": nil, "status": "active",
                "startDate": nil,
            ]
        }
        return .success(["items": .array(people), "total": .number(Double(people.count))])
    }

    private static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    private static func mayUse(_ owner: String?, _ person: PreviewPerson, _ state: PreviewState) -> Bool {
        reach("documents", person, state) == "all" || (owner != nil && owner == person.employeeID)
    }

    private static func list(
        _ call: PreviewRequest, _ person: PreviewPerson, _ rows: [PreviewJSON], _ state: PreviewState
    ) -> PreviewReply {
        let wanted = call.query["employeeId"]
        let visible = rows.filter { row in
            mayUse(row["employeeId"].text, person, state) && (wanted == nil || row["employeeId"].text == wanted)
        }
        return .success(["items": .array(visible)])
    }

    private static func download(
        _ id: String, _ person: PreviewPerson, _ rows: [PreviewJSON], _ state: PreviewState
    ) -> PreviewReply {
        guard let row = rows.first(where: { $0["id"].text == id }),
              mayUse(row["employeeId"].text, person, state)
        else { return .refusal(404, "not_found", "This was not found.") }
        return .success([
            "signedUrl": .string(storageHost + id + "/file.pdf?token=sample"), "expiresInSeconds": 300,
            "filename": .string((row["title"].text ?? "document") + ".pdf"),
        ])
    }

    private static func sign(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard let size = call.body["byteSize"].double, size > 0, size <= 10_485_760,
              call.body["purpose"].text == "document"
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        state.signIns += 1
        let path = "documents/upload-\(state.signIns)"
        return .success([
            "uploadUrl": .string(storageHost + path + "?token=sample"), "storagePath": .string(path),
            "bucket": "sample", "method": "PUT", "expiresInSeconds": 300, "maxBytes": 10_485_760,
        ])
    }

    private static func register(
        _ call: PreviewRequest, _ person: PreviewPerson, _ rows: [PreviewJSON], _ state: inout PreviewState
    ) -> PreviewReply {
        let body = call.body
        guard let employee = body["employeeId"].text, mayUse(employee, person, state) else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        guard let title = body["title"].text, (1 ... 200).contains(title.count),
              let category = body["category"].text, body["storagePath"].text != nil
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        let id = PreviewClock.id(9000 + rows.count)
        let row = document(id, employee, title, category, expires: .null)
        state.tables["documents"] = [row] + rows
        return .success([
            "id": .string(id), "employeeId": .string(employee), "title": .string(title),
            "category": .string(category),
        ])
    }

    private static func document(
        _ id: String, _ employee: String, _ title: String, _ category: String, expires: PreviewJSON
    ) -> PreviewJSON {
        [
            "id": .string(id), "employeeId": .string(employee), "title": .string(title),
            "category": .string(category), "issuedAt": nil, "expiresAt": expires,
            "createdAt": .string(PreviewClock.now),
        ]
    }

    private static func seed() -> [PreviewJSON] {
        let mona = PreviewClock.id(201)
        return [
            document(
                PreviewClock.id(9101), mona, "Sample contract", "contract", expires: .string(PreviewClock.day(400))
            ),
            document(
                PreviewClock.id(9102), mona, "Sample passport", "passport", expires: .string(PreviewClock.day(12))
            ),
            document(
                PreviewClock.id(9103), PreviewClock.id(202), "Sample visa", "visa",
                expires: .string(PreviewClock.day(-3))
            ),
        ]
    }
}
#endif
