#if DEBUG
import Foundation

/// Synthetic candidate intake and CV storage. No external address, real file or notification.
enum PreviewHiringIntake {
    private static let cvs = "hiring.cv"
    private static let limit = CandidateCVKind.limit

    static func canAdd(_ person: PreviewPerson, _ state: PreviewState) -> Bool {
        PreviewHiring.may("candidates", person, state)
    }

    static func create(
        _ call: PreviewRequest, _ rows: [PreviewJSON], _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard canAdd(person, state) else { return denied }
        let body = call.body
        guard let name = body["name"].text, (1 ... 200).contains(name.utf16.count) else {
            return PreviewHiring.invalid()
        }
        let active = rows.filter { $0["archivedAt"] == .null }
        let duplicates = active.contains { row in
            let email = body["email"].text
            let phone = body["phone"].text
            return (email != nil && row["email"].text == email)
                || (phone != nil && row["phone"].text == phone)
                || (body["distinct"] != true && row["name"].text == name)
        }
        guard !duplicates else { return .refusal(409, "conflict") }
        let id = PreviewClock.id(7800 + rows.count)
        let row: PreviewJSON = [
            "id": .string(id), "name": .string(name), "title": body["title"], "company": body["company"],
            "city": body["city"], "exp": body["experience"], "skills": [], "source": body["source"],
            "email": body["email"], "phone": body["phone"], "currentSalary": nil, "expectedSalary": nil,
            "noticePeriod": nil, "talentPool": false, "warm": false, "archivedAt": nil,
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
        state.tables[PreviewHiring.candidateTable] = [row] + rows
        let result = attachRole(call, id, &state)
        return .created(["id": .string(id), "application": .string(result)])
    }

    private static func attachRole(_ call: PreviewRequest, _ id: String, _ state: inout PreviewState) -> String {
        guard let role = call.body["roleId"].text else { return "not_requested" }
        let open = state.rows(PreviewHiring.roleTable, seed: PreviewHiringSeed.roles)
        guard open.contains(where: { $0["id"].text == role && $0["status"] == "open" }) else { return "failed" }
        let existing = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
        let app: PreviewJSON = [
            "id": .string(PreviewClock.id(7900 + existing.count)), "candidateId": .string(id),
            "roleId": .string(role), "stageKey": "sourced", "sourceChannel": nil, "matchScore": nil,
            "via": nil, "hiringLinkId": nil, "enteredStageAt": .string(PreviewClock.now), "archivedAt": nil,
            "createdAt": .string(PreviewClock.now), "updatedAt": .string(PreviewClock.now),
        ]
        state.tables[PreviewHiring.applicationTable] = [app] + existing
        return "saved"
    }

    private static var denied: PreviewReply {
        .refusal(403, "forbidden")
    }

    private static func canUpload(_ candidate: PreviewJSON, _ person: PreviewPerson, _ state: PreviewState) -> Bool {
        candidate["archivedAt"] == .null && PreviewHiring.may("candidates", person, state)
    }

    static func sign(_ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        guard state.features.contains("hiring"), let id = call.body["candidateId"].text,
              let candidate = state.rows(PreviewHiring.candidateTable, seed: PreviewHiringSeed.candidates)
                  .first(where: { $0["id"].text == id }), canUpload(candidate, person, state)
        else { return denied }
        guard let name = call.body["filename"].text,
              let kind = CandidateCVKind(rawValue: (name as NSString).pathExtension.lowercased()),
              call.body["contentType"].text == kind.contentType,
              let bytes = call.body["byteSize"].double, bytes > 0, bytes <= Double(limit)
        else { return PreviewHiring.invalid() }
        state.signIns += 1
        let path = "\(person.userID)/\(id)/\(state.signIns)_cv.\(kind.rawValue)"
        return .success([
            "uploadUrl": .string(PreviewDocuments.storageHost + path + "?token=sample"),
            "storagePath": .string(path), "bucket": "sample-cv", "method": "PUT",
            "expiresInSeconds": 300, "maxBytes": .number(Double(limit)),
        ])
    }

    static func cv(
        _ call: PreviewRequest, _ rest: [String], _ candidate: PreviewJSON, _ person: PreviewPerson,
        _ state: inout PreviewState
    ) -> PreviewReply? {
        let upload = canUpload(candidate, person, state)
        let latest = state.tables[cvs]?.last { $0["candidateId"] == candidate["id"] }
        let open = PreviewHiring.may("candidates", person, state) && latest != nil
        if call.method == "GET", rest.count == 2 {
            return .success(["canUpload": .bool(upload), "canOpen": .bool(open)])
        }
        if call.method == "POST", rest.count == 3, rest.last == "open" {
            guard open, let path = latest?["storagePath"].text, let kind = latest?["kind"] else { return denied }
            return .success([
                "url": .string(PreviewDocuments.storageHost + path + "?token=sample"),
                "kind": kind, "expiresInSeconds": 300,
            ])
        }
        guard call.method == "POST", rest.count == 2, upload,
              let id = candidate["id"].text, let path = call.body["storagePath"].text,
              path.hasPrefix(person.userID + "/" + id + "/"),
              state.tables["uploaded"]?.contains(.string(path)) == true,
              let kind = CandidateCVKind(rawValue: (path as NSString).pathExtension)
        else { return denied }
        state.tables[cvs, default: []].append([
            "candidateId": candidate["id"], "storagePath": .string(path), "kind": .string(kind.rawValue),
        ])
        return .success(["id": candidate["id"]])
    }
}
#endif
