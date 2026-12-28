#if DEBUG
import Foundation

/// Own profile, signed-in devices, account deletion and push addresses.
enum PreviewAccountArea {
    private static let notLinked = "Your account is not linked to an employee record. Ask HR."

    /// Answers before sign-in handling: a deleted account can do nothing any more.
    @Sendable
    static func closedAccountGate(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        let closed = state.tables["deleted-accounts", default: []].compactMap(\.text)
        guard !closed.isEmpty else { return nil }
        let refresh = call.body["refreshToken"].text
        let email = call.body["email"].text
        let person = PreviewPerson.allCases.first { person in
            call.person == person || email == person.email
                || refresh?.hasPrefix("refresh-\(person.rawValue)-") == true
        }
        guard let person, closed.contains(person.rawValue) else { return nil }
        return .refusal(401, "unauthenticated", "Authentication is required.")
    }

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person else { return nil }
        switch (call.method, call.path) {
        case ("GET", "/v1/profile"): return profile(person, &state)
        case ("PATCH", "/v1/profile"): return update(call, person, &state)
        case ("GET", "/v1/account/deletion"): return .success(deletionState(person, state))
        case ("POST", "/v1/account/deletion"): return delete(call, person, &state)
        case ("GET", "/v1/account/sessions"):
            return .success(["sessions": .array(sessions(person, &state))])
        case ("POST", "/v1/account/sessions/sign-out-all"): return signOutOthers(person, &state)
        case ("PUT", "/v1/push/tokens"): return register(call, &state)
        default: break
        }
        if call.method == "DELETE", let id = call.pieces(after: "/v1/account/sessions")?.first {
            return signOut(id, person, &state)
        }
        if call.method == "DELETE", let id = call.pieces(after: "/v1/push/tokens")?.first {
            state.tables["push", default: []].removeAll { $0["deviceId"].text == id }
            return .success(["removed": true, "deviceId": .string(id)])
        }
        return nil
    }

    // MARK: Profile

    private static func profile(_ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        guard person.employeeID != nil else { return .refusal(404, "not_found", notLinked) }
        return .success(row(person, &state))
    }

    private static func row(_ person: PreviewPerson, _ state: inout PreviewState) -> PreviewJSON {
        let seed: PreviewJSON = [
            "name": .string(person.name), "email": .string(person.email), "phone": "01012345678",
            "position": "Accountant", "department": "Finance", "managerName": "Sample Manager",
            "startDate": "2024-03-03", "code": "E-014", "emergencyContact": nil,
            "preferredName": nil, "homeAddress": nil, "emergencyRelationship": nil,
            "paymentMethod": "bank", "account": "····4821",
        ]
        return state.rows("profile-\(person.rawValue)") { [seed] }.first ?? .null
    }

    private static func update(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard person.employeeID != nil else { return .refusal(404, "not_found", notLinked) }
        var data = row(person, &state)
        let before = data
        let details = ["preferredName": 80, "homeAddress": 300, "emergencyRelationship": 60]
            .compactMap { key, limit in call.body[key].text.map { (key, $0, limit) } }
        if !details.isEmpty {
            guard details.allSatisfy({ $0.1.count <= $0.2 }) else {
                return .refusal(400, "validation_error", "That is too long.")
            }
            for (key, value, _) in details {
                data[key] = value.isEmpty ? nil : .string(value)
            }
        } else if let phone = call.body["phone"].text {
            guard isPhone(phone) else {
                return .refusal(400, "validation_error", "Enter a phone number of 7 to 15 digits.")
            }
            data["phone"] = .string(phone)
        } else {
            let contact = call.body["emergencyContact"]
            guard let name = contact["name"].text, !name.isEmpty, name.count <= 80 else {
                return .refusal(400, "validation_error", "Enter the contact's name.")
            }
            guard let phone = contact["phone"].text, isPhone(phone) else {
                return .refusal(400, "validation_error", "Enter a contact number of 7 to 15 digits.")
            }
            data["emergencyContact"] = ["name": .string(name), "phone": .string(phone)]
        }
        state.tables["profile-\(person.rawValue)"] = [data]
        return .success(["changed": .bool(data != before)])
    }

    private static func isPhone(_ value: String) -> Bool {
        let allowed = Set("+()-. 0123456789")
        let digits = value.filter(\.isNumber).count
        return value.count <= 32 && value.allSatisfy(allowed.contains) && (7 ... 15).contains(digits)
    }

    // MARK: Devices

    private static func sessions(_ person: PreviewPerson, _ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("sessions-\(person.rawValue)") {
            let agents = [
                "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) Version/17.0 Mobile Safari/604.1",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36",
                "node",
            ]
            return agents.enumerated().map { index, agent in
                [
                    "id": .string(PreviewClock.id(index == 0 ? 300 + person.number : 500 + index)),
                    "current": .bool(index == 0), "createdAt": .string(PreviewClock.instant(-index - 1)),
                    "updatedAt": .string(PreviewClock.instant(-index)), "userAgent": .string(agent), "ip": nil,
                ]
            }
        }
    }

    static func signInAnotherDevice(_ person: PreviewPerson, _ state: inout PreviewState) {
        var rows = sessions(person, &state)
        rows.append([
            "id": .string(UUID().uuidString.lowercased()), "current": false,
            "createdAt": .string(PreviewClock.instant(0)), "updatedAt": .string(PreviewClock.instant(0)),
            "userAgent": "Sample browser", "ip": nil,
        ])
        state.tables["sessions-\(person.rawValue)"] = rows
    }

    private static func signOut(
        _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        var rows = sessions(person, &state)
        guard let found = rows.first(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "This device was not found.")
        }
        guard found["current"] != .bool(true) else {
            return .refusal(409, "conflict", "This is the device you are using. Sign out instead.")
        }
        rows.removeAll { $0["id"].text == id }
        state.tables["sessions-\(person.rawValue)"] = rows
        return .success(["revoked": true, "sessionId": .string(id)])
    }

    private static func signOutOthers(_ person: PreviewPerson, _ state: inout PreviewState) -> PreviewReply {
        let rows = sessions(person, &state)
        let kept = rows.filter { $0["current"] == .bool(true) }
        state.tables["sessions-\(person.rawValue)"] = kept
        return .success(["signedOutCount": .number(Double(rows.count - kept.count)), "keptCurrent": true])
    }

    // MARK: Deletion

    private static func block(_ person: PreviewPerson, _ state: PreviewState) -> String? {
        if let forced = state.deletionBlocks[person] {
            return forced
        }
        return switch person {
        case .owner: "founder"
        case .office: "last_admin"
        default: nil
        }
    }

    private static let removes: PreviewJSON = ["sign_in", "profile", "personal_details", "dina"]
    private static let keeps: PreviewJSON = ["payroll", "payslips", "attendance", "leave", "documents", "audit"]

    private static func deletionState(_ person: PreviewPerson, _ state: PreviewState) -> PreviewJSON {
        [
            "orgId": .string(PreviewAccounts.organizationID), "workspace": "Sample Company",
            "lifecycle": .string(person == .suspended ? "suspended" : "active"),
            "canDelete": .bool(block(person, state) == nil),
            "blocked": block(person, state).map(PreviewJSON.string) ?? nil,
            "confirmation": "DELETE", "removes": removes, "keeps": keeps,
        ]
    }

    private static func delete(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard call.body["confirm"].text == "DELETE" else {
            return .refusal(400, "validation_error", "Type DELETE to confirm account deletion.")
        }
        guard block(person, state) == nil else {
            return .refusal(409, "conflict", "This account cannot be deleted yet.")
        }
        state.tables["deleted-accounts", default: []].append(.string(person.rawValue))
        return .success(["deleted": true, "removes": removes, "keeps": keeps])
    }

    // MARK: Push

    private static func register(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard let device = call.body["deviceId"].text, let token = call.body["fcmToken"].text, token.count >= 20
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        state.tables["push", default: []].removeAll { $0["deviceId"].text == device }
        state.tables["push", default: []].append(call.body)
        return .success(["registered": true, "deviceId": .string(device)])
    }
}
#endif
