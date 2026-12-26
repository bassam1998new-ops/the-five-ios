#if DEBUG
import Foundation

/// Invented staff records, with the refusals the server makes.
enum PreviewPeople {
    private struct Seed {
        let id: String
        let name: String
        let title: String
        let department: String
        let status: String
        var manager: PreviewPerson?
    }

    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/people"), let person = call.person else { return nil }
        switch (call.method, pieces.count) {
        case ("GET", 0): return list(call, person, &state)
        case ("POST", 0): return PreviewPeopleRecords.add(call, person, &state)
        case ("GET", 1) where pieces[0] == "options": return PreviewPeopleRecords.options(person, &state)
        case ("GET", 1): return detail(pieces[0], person, &state)
        case ("PATCH", 2) where pieces[1] == "details":
            return PreviewPeopleRecords.save(call, pieces[0], person, &state)
        case ("PATCH", 1): return update(call, pieces[0], person, &state)
        case ("GET", 2) where pieces[1] == "sign-in": return PreviewPeopleAccess.signIn(pieces[0], person, &state)
        case ("POST", 2) where pieces[1] == "invite":
            return PreviewPeopleAccess.invite(call, pieces[0], person, &state)
        case ("POST", 3) where pieces[1] == "sign-in":
            return PreviewPeopleAccess.change(pieces[2], pieces[0], person, &state)
        default: return nil
        }
    }

    static func reach(_ section: String, _ person: PreviewPerson, _ state: PreviewState) -> String {
        state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
    }

    static func denied() -> PreviewReply {
        .refusal(403, "forbidden", "You do not have access to this.")
    }

    // MARK: Rows

    static func rows(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("people") {
            let linked: [Seed] = [
                seed(.employee, "Designer", "Design", "active", manager: .lead),
                seed(.owner, "Founder", "Management", "active"),
                seed(.lead, "Team lead", "Design", "active", manager: .owner),
                seed(.terms, "Accountant", "Finance", "on_leave", manager: .owner),
                seed(.mfa, "Engineer", "Engineering", "offboarded"),
            ]
            let others = ["Karim Sample", "Nour Sample", "Salma Sample", "Tarek Sample"].enumerated().map { item in
                Seed(
                    id: PreviewClock.id(250 + item.offset), name: item.element, title: "Specialist",
                    department: "Operations", status: "active", manager: .owner
                )
            }
            return (linked + others).map(row)
        }
    }

    private static func seed(
        _ person: PreviewPerson, _ title: String, _ department: String, _ status: String,
        manager: PreviewPerson? = nil
    ) -> Seed {
        let name = person == .terms || person == .mfa ? "\(person.rawValue.capitalized) Sample" : person.name
        return Seed(
            id: person.employeeID ?? "", name: name, title: title, department: department, status: status,
            manager: manager
        )
    }

    private static func row(_ seed: Seed) -> PreviewJSON {
        let slug = seed.name.lowercased().replacingOccurrences(of: " ", with: ".")
        return [
            "id": .string(seed.id), "personId": .string(seed.id), "name": .string(seed.name),
            "birthDate": .null, "nationalId": .null,
            "email": .string("\(slug)@example.invalid"), "phone": "+20 100 000 0000", "title": .string(seed.title),
            "department": .string(seed.department), "branch": "Cairo", "code": .string("E-" + seed.id.suffix(3)),
            "status": .string(seed.status), "startDate": .string(PreviewClock.day(-400)),
            "endDate": seed.status == "offboarded" ? .string(PreviewClock.day(-30)) : .null,
            "managerId": seed.manager?.employeeID.map(PreviewJSON.string) ?? .null,
            "managerName": seed.manager.map { .string($0.name) } ?? .null,
        ]
    }

    /// A team lead sees their own team, everyone else with access sees the company.
    private static func visible(_ person: PreviewPerson, _ state: inout PreviewState) -> [PreviewJSON]? {
        switch reach("people", person, state) {
        case "all": rows(&state)
        case "team": rows(&state).filter { $0["managerId"].text == person.employeeID }
        default: nil
        }
    }

    static func canEdit(_ person: PreviewPerson, _ state: PreviewState) -> Bool {
        reach("people", person, state) == "all"
    }

    // MARK: Reads

    private static func list(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard let all = visible(person, &state) else { return denied() }
        let status = call.query["status"] ?? "all"
        let text = call.query["q"]?.lowercased() ?? ""
        let department = call.query["department"]?.lowercased()
        let matches = all.filter { row in
            let words = ["name", "title", "department", "branch"].compactMap { row[$0].text?.lowercased() }
            return (status == "all" || row["status"].text == status)
                && (department == nil || row["department"].text?.lowercased() == department)
                && (text.isEmpty || words.contains { $0.contains(text) })
        }
        let limit = Int(call.query["limit"] ?? "") ?? 50
        let offset = Int(call.query["offset"] ?? "") ?? 0
        guard (1 ... 100).contains(limit), offset >= 0 else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        let keys = ["id", "personId", "name", "title", "department", "branch", "status", "startDate"]
        let items: [PreviewJSON] = matches.dropFirst(offset).prefix(limit).map { row in
            .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, row[$0]) }))
        }
        return .success(["items": .array(items), "total": .number(Double(matches.count))])
    }

    private static func detail(
        _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        let own = person.employeeID == id
        let seen = visible(person, &state)
        guard own || seen != nil else { return denied() }
        guard let row = rows(&state).first(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "This person was not found.")
        }
        guard own || seen?.contains(row) == true else { return denied() }
        var item = row
        let editable = canEdit(person, state)
        item["canEdit"] = .bool(editable)
        item["birthDate"] = editable ? row["birthDate"] : .null
        item["nationalId"] = editable ? row["nationalId"] : .null
        return .success(item)
    }

    // MARK: Writes

    private static func update(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard call.key != nil else { return .refusal(400, "validation_error", "A request key is required.") }
        guard canEdit(person, state) else { return denied() }
        var all = rows(&state)
        guard let index = all.firstIndex(where: { $0["id"].text == id }) else {
            return .refusal(404, "not_found", "This person was not found.")
        }
        var row = all[index]
        if let status = call.body["status"].text {
            guard status != "offboarded" || id != PreviewPerson.owner.employeeID else {
                return .refusal(403, "forbidden", "The owner account is protected.")
            }
            row["status"] = .string(status)
            row["endDate"] = status == "offboarded" ? .string(PreviewClock.day(0)) : .null
        }
        all[index] = row
        state.tables["people"] = all
        return .success(["id": .string(id), "updated": true])
    }
}
#endif
