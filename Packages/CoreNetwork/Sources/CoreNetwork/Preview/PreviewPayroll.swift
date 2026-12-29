#if DEBUG
import Foundation

/// Invented payroll, with the states and refusals the service applies. Amounts are in hundredths.
enum PreviewPayroll {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/payroll"), let person = call.person,
              state.features.contains("payroll")
        else { return nil }
        guard PreviewPeople.reach("payroll", person, state) == "all" else {
            return .refusal(403, "forbidden", "You do not have permission to manage payroll.")
        }
        if pieces.count >= 5, pieces[0] == "runs", pieces[2] == "people", pieces[4] == "pay-items" {
            return payItems(call, pieces, &state)
        }
        switch (call.method, pieces.count, pieces.first) {
        case ("GET", 1, "hub"): return hub(&state)
        case ("GET", 1, "runs"): return list(call, &state)
        case ("POST", 1, "runs"): return create(call, person, &state)
        case ("GET", 1, "employees"): return employees(call, &state)
        case ("GET", 1, "settings"): return .success(settings(&state))
        case ("PATCH", 1, "settings"): return update(call, &state)
        case ("GET", 2, "runs"): return detail(pieces[1], &state)
        case ("GET", 3, "runs") where pieces[2] == "delivery": return delivery(pieces[1], &state)
        case ("GET", 3, "runs") where pieces[2] == "export": return export(pieces[1], &state)
        case ("POST", 3, "runs") where pieces[2] == "actions": return act(call, pieces[1], person, &state)
        case ("POST", 3, "runs") where pieces[2] == "calculate": return calculate(call, pieces[1], &state)
        case ("POST", 3, "runs") where pieces[2] == "reopen": return reopen(call, pieces[1], &state)
        default: return nil
        }
    }

    private static func status(_ run: PreviewJSON) -> String {
        run["archived"] == .bool(true) ? "cancelled" : run["status"].text ?? "draft"
    }

    private static func summary(_ run: PreviewJSON, _ state: inout PreviewState) -> PreviewJSON {
        let sums = totals(items(run["id"].text ?? "", &state))
        var result: [String: PreviewJSON] = ["status": .string(status(run))]
        for key in ["id", "period", "currency", "createdBy", "reviewedBy", "approvedBy", "reviewedAt"] {
            result[key] = run[key]
        }
        for key in ["approvedAt", "paidAt", "createdAt", "updatedAt"] {
            result[key] = run[key]
        }
        for key in ["itemCount", "grossMinor", "totalDeductionsMinor", "netMinor", "employerCostMinor"] {
            result[key] = sums[key]
        }
        return .object(result)
    }

    /// Cancelled runs are archived: they leave every list and keep their month taken.
    private static func current(_ state: inout PreviewState) -> [PreviewJSON] {
        runs(&state).filter { $0["archived"] != .bool(true) }
            .sorted { ($0["period"].text ?? "") > ($1["period"].text ?? "") }
    }

    // MARK: Reads

    private static func hub(_ state: inout PreviewState) -> PreviewReply {
        let rows = current(&state).map { summary($0, &state) }
        let open = rows.filter { $0["status"].text != "paid" }
        let paid = rows.first { $0["status"].text == "paid" }
        let enrolled = profiles(&state).filter { $0["active"] == .bool(true) && $0["enrollmentStatus"] == "confirmed" }
        let count: (String) -> PreviewJSON = { wanted in
            .number(Double(rows.filter { $0["status"].text == wanted }.count))
        }
        return .success([
            "orgId": .string(PreviewAccounts.organizationID), "currency": "EGP",
            "payDay": settings(&state)["payDay"],
            "kpis": [
                "enrolledEmployees": .number(Double(enrolled.count)), "activeRuns": .number(Double(open.count)),
                "pendingReviewCount": count("draft"), "pendingApprovalCount": count("reviewed"),
                "latestPaidNetMinor": paid?["netMinor"] ?? .null,
            ],
            "activeRun": open.first ?? .null, "recentRuns": .array(Array(rows.prefix(10))),
        ])
    }

    private static func paging(_ call: PreviewRequest) -> (page: Int, limit: Int)? {
        let page = call.query["page"].map { Int($0) ?? 0 } ?? 1
        let limit = call.query["limit"].map { Int($0) ?? 0 } ?? 25
        return (1 ... 10000).contains(page) && (1 ... 100).contains(limit) ? (page, limit) : nil
    }

    private static func paged(_ rows: [PreviewJSON], _ call: PreviewRequest) -> PreviewReply {
        guard let (page, limit) = paging(call) else {
            return .refusal(400, "validation_error", "Invalid pagination parameters.")
        }
        let offset = (page - 1) * limit
        let items = Array(rows.dropFirst(offset).prefix(limit))
        return .success([
            "items": .array(items), "page": .number(Double(page)), "limit": .number(Double(limit)),
            "total": .number(Double(rows.count)), "hasMore": .bool(offset + items.count < rows.count),
        ])
    }

    private static func list(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        let wanted = call.query["status"]
        let rows = current(&state).filter { wanted == nil || $0["status"].text == wanted }
        return paged(rows.map { summary($0, &state) }, call)
    }

    private static func find(_ id: String, _ state: inout PreviewState) -> PreviewJSON? {
        runs(&state).first { $0["id"].text == id }
    }

    static func missing() -> PreviewReply {
        .refusal(404, "not_found", "Payroll run not found.")
    }

    static func detail(_ id: String, _ state: inout PreviewState) -> PreviewReply {
        guard let run = find(id, &state) else { return missing() }
        let rows = items(id, &state)
        var result: [String: PreviewJSON] = [
            "status": .string(status(run)), "inputVersion": run["inputVersion"],
            "calculationVersion": run["calculationVersion"], "calculationState": run["calculationState"],
            "calculatedAt": run["calculatedAt"], "totals": .object(totals(rows)), "items": .array(rows),
        ]
        for key in ["id", "period", "currency", "createdBy", "reviewedBy", "reviewedAt", "approvedBy"] {
            result[key] = run[key]
        }
        result["approvedAt"] = run["approvedAt"]
        result["paidAt"] = run["paidAt"]
        return .success(.object(result))
    }

    private static func delivery(_ id: String, _ state: inout PreviewState) -> PreviewReply {
        guard let run = find(id, &state) else { return missing() }
        let rows = items(id, &state)
        let sent = rows.filter { $0["emailStatus"] == "sent" }.count
        let failed = rows.filter { $0["emailStatus"] == "failed" }.count
        return .success([
            "runId": .string(id), "period": run["period"],
            "counts": [
                "total": .number(Double(rows.count)), "sent": .number(Double(sent)),
                "pending": .number(Double(rows.count - sent - failed)), "failed": .number(Double(failed)),
            ],
            "items": .array(rows.map { row in
                [
                    "itemId": row["id"], "employeeId": row["employeeId"], "employeeName": row["employeeName"],
                    "emailStatus": row["emailStatus"], "emailedAt": row["emailedAt"],
                ]
            }),
        ])
    }

    private static func export(_ id: String, _ state: inout PreviewState) -> PreviewReply {
        guard find(id, &state) != nil else { return missing() }
        let header = "employee_code,employee_name,net_minor"
        let lines = items(id, &state).map { row in
            "\(row["empCode"].text ?? ""),\(row["employeeName"].text ?? ""),\(Int(row["netMinor"].double ?? 0))"
        }
        return .file(Data((([header] + lines).joined(separator: "\n") + "\n").utf8), "text/csv; charset=utf-8")
    }

    private static func employees(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        paged(profiles(&state), call)
    }

    // MARK: Settings

    static func settings(_ state: inout PreviewState) -> PreviewJSON {
        let rows = state.rows("payrollSettings") {
            let row: PreviewJSON = [
                "orgId": .string(PreviewAccounts.organizationID), "calcMode": "simple", "workingDaysBasis": "30",
                "dailyHours": 8, "requiredMonthlyHours": .null, "payDay": 28, "attendanceSource": "manual",
                "attendanceClosingDay": .null, "autoUnpaidLeave": true,
                "paymentMethodsEnabled": ["bank", "cash"], "payslipLanguage": "bilingual",
                "updatedAt": .string(PreviewClock.instant(-60)),
            ]
            return [row]
        }
        return rows[0]
    }

    private static func update(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard call.key != nil else { return .refusal(400, "validation_error", "A request key is required.") }
        guard case let .object(changes) = call.body, valid(call.body) else {
            return .refusal(400, "validation_error", "The settings are not valid.")
        }
        var row = settings(&state)
        for (key, value) in changes {
            row[key] = value
        }
        row["updatedAt"] = .string(PreviewClock.now)
        state.tables["payrollSettings"] = [row]
        return .success(["id": .string(PreviewAccounts.organizationID), "status": "updated"])
    }

    private static func valid(_ body: PreviewJSON) -> Bool {
        func within(_ key: String, _ low: Double, _ high: Double) -> Bool {
            body[key].double.map { $0 > low && $0 <= high } ?? true
        }
        return within("payDay", 0, 31) && within("attendanceClosingDay", 0, 31) && within("dailyHours", 0, 24)
            && within("requiredMonthlyHours", 0, 744)
    }

    // MARK: Writes

    private static func create(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard call.key != nil else { return .refusal(400, "validation_error", "A request key is required.") }
        guard let period = call.body["period"].text,
              period.range(of: #"^\d{4}-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil
        else { return .refusal(400, "validation_error", "The month is not valid.") }
        var all = runs(&state)
        guard !all.contains(where: { $0["period"].text == period }) else {
            return .refusal(409, "conflict", "A payroll run already exists for this period.")
        }
        var row = run(all.count + 1, period, "draft", by: person.userID)
        row["calculationVersion"] = .null
        row["calculationState"] = "stale"
        row["calculatedAt"] = .null
        row["currency"] = .string(call.body["currency"].text?.uppercased() ?? "EGP")
        row["createdAt"] = .string(PreviewClock.now)
        row["updatedAt"] = .string(PreviewClock.now)
        all.append(row)
        state.tables["payrollRuns"] = all
        return .created(["id": row["id"], "period": row["period"], "status": "draft", "currency": row["currency"]])
    }

    private static let steps: [String: (from: [String], to: String)] = [
        "submit_review": (["draft"], "reviewed"), "approve": (["reviewed"], "approved"),
        "mark_paid": (["approved"], "paid"), "cancel": (["draft", "reviewed"], "cancelled"),
    ]

    private static func act(
        _ call: PreviewRequest, _ id: String, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply {
        guard call.key != nil, let action = call.body["action"].text, let step = steps[action] else {
            return .refusal(400, "validation_error", "The request is not valid.")
        }
        var all = runs(&state)
        guard let index = all.firstIndex(where: { $0["id"].text == id }) else { return missing() }
        var row = all[index]
        guard step.from.contains(status(row)) else {
            return .refusal(409, "conflict", "This action is not valid for the payroll run's current status.")
        }
        if action == "approve", [row["createdBy"].text, row["reviewedBy"].text].contains(person.userID) {
            return .refusal(403, "forbidden", "You cannot approve a payroll run that you created or reviewed.")
        }
        if action == "submit_review" || action == "approve" {
            guard row["calculationVersion"] != .null else {
                return .refusal(409, "conflict", "Calculate this payroll run before continuing.")
            }
            if let seen = call.body["calculationVersion"].double, seen != row["calculationVersion"].double {
                let message = "This payroll run changed. Reload it and check the figures again."
                return .refusal(409, "conflict", message)
            }
        }
        let now = PreviewJSON.string(PreviewClock.now)
        if action == "cancel" {
            row["archived"] = true
        } else {
            row["status"] = .string(step.to)
        }
        switch action {
        case "submit_review": (row["reviewedBy"], row["reviewedAt"]) = (.string(person.userID), now)
        case "approve": (row["approvedBy"], row["approvedAt"]) = (.string(person.userID), now)
        case "mark_paid": row["paidAt"] = now
        default: break
        }
        row["updatedAt"] = now
        all[index] = row
        state.tables["payrollRuns"] = all
        return .success(["id": .string(id), "status": .string(step.to)])
    }
}
#endif
