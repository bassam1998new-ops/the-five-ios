#if DEBUG
import Foundation

/// The people who can sign in to the preview server. Sign in as `<name>@example.invalid`.
public enum PreviewPerson: String, CaseIterable, Sendable {
    /// Linked employee, own data only.
    case employee
    /// Runs the company and also has an employee record.
    case owner
    /// Leads a team and has an employee record.
    case lead
    /// Works in the office tools with no employee record.
    case office
    /// Signed in, but nothing is set up for this account.
    case unlinked
    /// Must accept the terms first.
    case terms
    /// Must finish the second sign-in step.
    case mfa
    /// The company account is paused.
    case suspended

    public static let password = "Preview-246810"
    public static let code = "246810"

    public var email: String {
        "\(rawValue)@example.invalid"
    }

    /// Starts the app already signed in as this person.
    public var refreshCredential: String {
        "refresh-\(rawValue)-0"
    }

    var number: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }

    var name: String {
        switch self {
        case .employee: "Mona Sample"
        case .owner: "Omar Sample"
        case .lead: "Layla Sample"
        case .office: "Farah Sample"
        default: "Sample Person"
        }
    }

    var userID: String {
        PreviewClock.id(100 + number)
    }

    var employeeID: String? {
        switch self {
        case .employee, .owner, .lead, .terms, .mfa, .suspended: PreviewClock.id(200 + number)
        case .office, .unlinked: nil
        }
    }

    static let everySection = [
        "home", "overview", "ai", "pipeline", "candidates", "roles", "import", "payroll", "fingerprint", "people",
        "leaves", "documents", "assets", "projects", "finance", "reports", "tasks", "calendar", "archive", "audit",
        "developer", "settings", "profile",
    ]

    var reaches: [String: String] {
        switch self {
        case .owner, .office:
            Dictionary(uniqueKeysWithValues: Self.everySection.map { ($0, "all") })
        case .lead:
            Dictionary(uniqueKeysWithValues: Self.everySection.map { section in
                let team: Set = ["people", "leaves", "fingerprint", "home"]
                return (section, team.contains(section) ? "team" : section == "tasks" ? "mine" : "none")
            })
        case .employee, .unlinked, .terms, .mfa, .suspended:
            Dictionary(uniqueKeysWithValues: Self.everySection.map { section in
                let own: Set = ["home", "profile", "leaves", "fingerprint", "payroll", "documents"]
                return (section, own.contains(section) ? "mine" : "none")
            })
        }
    }
}

enum PreviewAccounts {
    static let organizationID = PreviewClock.id(1)

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        switch call.path {
        case "/v1/config": return .success(configuration(state))
        case "/v1/auth/sign-in": return signIn(call, &state)
        case "/v1/auth/refresh": return refresh(call, &state)
        case "/v1/auth/password-reset": return .success(["sent": true])
        default: break
        }
        guard let person = call.person else {
            return .refusal(401, "unauthenticated", "Authentication is required.")
        }
        switch call.path {
        case "/v1/auth/sign-out": return .success(["signedOut": true])
        case "/v1/auth/mfa/factors":
            let factor: PreviewJSON = [
                "id": .string(PreviewClock.id(900)), "friendlyName": "Sample app",
                "factorType": "totp", "status": "verified",
            ]
            return .success(["factors": [factor]])
        case "/v1/auth/mfa/verify":
            guard call.body["code"].text == PreviewPerson.code else {
                return .refusal(401, "unauthenticated", "Invalid or expired verification code.")
            }
            var data = tokens(person, &state, verified: true)
            data["aal"] = "aal2"
            return .success(data)
        case "/v1/auth/terms/accept":
            state.acceptedTerms.insert(person)
            return .success(["accepted": true, "version": call.body["version"]])
        case "/v1/session": return session(person, call, state)
        default: break
        }
        // Like the real server, a paused company still lets a person delete their own account.
        if person == .suspended, call.path == "/v1/account/deletion" {
            return nil
        }
        if case let .failure(status, code, message) = session(person, call, state) {
            return .failure(status, code, message)
        }
        return nil
    }

    private static func configuration(_ state: PreviewState) -> PreviewJSON {
        [
            "platform": "ios", "minSupportedCode": 1, "recommendedCode": 1, "latestCode": 1, "latestName": "1.0",
            "updateUrl": "https://example.invalid/app", "maintenanceEnabled": .bool(state.maintenance),
            "maintenanceTitleEn": "We’ll be back soon", "maintenanceTitleAr": "سنعود قريبًا",
            "maintenanceBodyEn": "Sample maintenance message.", "maintenanceBodyAr": "رسالة صيانة تجريبية.",
            "featureFlags": .object(Dictionary(uniqueKeysWithValues: state.features.map { ($0, .bool(true)) })),
        ]
    }

    private static func signIn(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard let person = PreviewPerson.allCases.first(where: { $0.email == call.body["email"].text }),
              call.body["password"].text == PreviewPerson.password
        else { return .refusal(401, "unauthenticated", "The email or password is not right.") }
        var data = tokens(person, &state, verified: false)
        data["userId"] = .string(person.userID)
        data["email"] = .string(person.email)
        return .success(data)
    }

    private static func refresh(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard let token = call.body["refreshToken"].text,
              let person = PreviewPerson.allCases.first(where: { token.hasPrefix("refresh-\($0.rawValue)-") })
        else { return .refusal(401, "unauthenticated") }
        return .success(tokens(person, &state, verified: token.hasSuffix("-verified")))
    }

    private static func tokens(
        _ person: PreviewPerson, _ state: inout PreviewState, verified: Bool
    ) -> PreviewJSON {
        state.signIns += 1
        let end = "\(person.rawValue)-\(state.signIns)" + (verified ? "-verified" : "")
        return ["accessToken": .string("access-" + end), "refreshToken": .string("refresh-" + end), "expiresIn": 3600]
    }

    private static func session(
        _ person: PreviewPerson, _ call: PreviewRequest, _ state: PreviewState
    ) -> PreviewReply {
        if person == .mfa, call.token?.hasSuffix("-verified") != true {
            return .refusal(403, "mfa_required", "Multi-factor authentication is required.")
        }
        if person == .terms, !state.acceptedTerms.contains(person) {
            return .refusal(403, "terms_required", "Please accept the current Terms of Service to continue.")
        }
        if person == .suspended {
            return .refusal(403, "workspace_suspended", "This workspace is currently suspended.")
        }
        let reaches = person.reaches.merging(state.reachChanges[person] ?? [:]) { _, changed in changed }
        let sections = reaches.filter { $0.value != "none" }.keys.sorted().map(PreviewJSON.string)
        var data: PreviewJSON = [
            "user_id": .string(person.userID), "email": .string(person.email),
            "session_id": .string(PreviewClock.id(300 + person.number)), "aal": "aal1",
            "org_id": .string(organizationID), "org_name": "Sample Company", "lifecycle": "active",
            "person_id": .string(PreviewClock.id(400 + person.number)),
            "authority": [
                "phase": "enforced", "actor_id": .string(person.userID), "org_id": .string(organizationID),
                "role": "sample", "title": nil,
                "employee_id": person.employeeID.map(PreviewJSON.string) ?? .null,
                "membership_generation": 1, "revision": 1, "base_sections": .array(sections),
                "effective_sections": .array(sections),
                "section_scopes": .object(reaches.mapValues(PreviewJSON.string)),
                "team_scope_denials": [], "live_bundles": [],
            ],
        ]
        if !state.missingHRSpaces.contains(person) {
            data["hr_spaces"] = spaces(person, reaches, state)
        }
        return .success(data)
    }

    /// Synthetic wire answers only: production never classifies people by a role or reach.
    private static func spaces(
        _ person: PreviewPerson, _ reaches: [String: String], _ state: PreviewState
    ) -> PreviewJSON {
        let staff = [PreviewPerson.owner, .lead, .office].contains(person)
        let management = staff && reaches["home"] != "none"
        let denied = reaches[staff ? "me" : "home"] == "none"
        let own: PreviewJSON = if denied || state.staleEmployeeLinks.contains(person) {
            ["kind": "none"]
        } else if let employeeID = person.employeeID {
            ["kind": "linked", "employee_id": .string(employeeID)]
        } else if staff {
            ["kind": "limited"]
        } else {
            ["kind": "none"]
        }
        return ["management_home": .bool(management), "employee_space": own]
    }
}
#endif
