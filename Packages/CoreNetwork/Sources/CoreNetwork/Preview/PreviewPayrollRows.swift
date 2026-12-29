#if DEBUG
import Foundation

/// The invented runs, pay rows and pay profiles.
extension PreviewPayroll {
    // MARK: Rows

    static func month(_ back: Int) -> String {
        let parts = PreviewClock.day(0).split(separator: "-").compactMap { Int($0) }
        let count = parts[0] * 12 + parts[1] - 1 - back
        return String(format: "%04d-%02d", count / 12, count % 12 + 1)
    }

    static func runs(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("payrollRuns") {
            let office = PreviewPerson.office.userID
            let owner = PreviewPerson.owner.userID
            return [
                run(1, month(2), "paid", by: office, approver: owner),
                run(2, month(1), "reviewed", by: office),
                run(3, month(0), "draft", by: owner),
            ]
        }
    }

    static func run(
        _ number: Int, _ period: String, _ status: String, by creator: String, approver: String? = nil
    ) -> PreviewJSON {
        let reviewed = status != "draft"
        return [
            "id": .string(PreviewClock.id(700 + number)), "period": .string(period), "status": .string(status),
            "currency": "EGP", "createdBy": .string(creator),
            "reviewedBy": reviewed ? .string(creator) : .null,
            "reviewedAt": reviewed ? .string(PreviewClock.instant(-20)) : .null,
            "approvedBy": approver.map(PreviewJSON.string) ?? .null,
            "approvedAt": approver == nil ? .null : .string(PreviewClock.instant(-19)),
            "paidAt": status == "paid" ? .string(PreviewClock.instant(-18)) : .null,
            "createdAt": .string(PreviewClock.instant(-25)), "updatedAt": .string(PreviewClock.instant(-18)),
            "archived": false, "inputVersion": 1, "calculationVersion": 1,
            "calculationState": "current", "calculatedAt": .string(PreviewClock.instant(-21)),
        ]
    }

    /// Fills the run's pay rows from the sample staff and counts one more calculation. A repeated key
    /// only reads the run.
    static func calculate(_ call: PreviewRequest, _ id: String, _ state: inout PreviewState) -> PreviewReply {
        guard let key = call.key else { return .refusal(400, "validation_error", "A request key is required.") }
        var all = runs(&state)
        guard let index = all.firstIndex(where: { $0["id"].text == id }) else { return missing() }
        if state.tables["payrollChanges", default: []].contains(.string(key)) {
            return detail(id, &state)
        }
        guard all[index]["status"] == "draft", all[index]["archived"] != .bool(true) else {
            let message = "This payroll run could not be calculated. Check its status, people and pay on the website."
            return .refusal(409, "conflict", message)
        }
        if items(id, &state).isEmpty {
            let staff = PreviewPeople.rows(&state)
            state.tables["payrollItems-" + id] = staff.prefix(3).enumerated().map { item($0.offset, $0.element, id) }
        }
        // A calculation saves the current input version; only an input edit advances it.
        // Keep the sample timestamp monotonic without a sleep or wall-clock timing dependency.
        let input = all[index]["inputVersion"].double ?? 1
        let previous = all[index]["calculatedAt"].text.flatMap { try? employeeInstant($0) }
        let now = Date()
        let calculatedAt = max(now, previous?.addingTimeInterval(1) ?? now)
        all[index]["calculationVersion"] = .number(input)
        all[index]["calculationState"] = "current"
        all[index]["calculatedAt"] = .string(calculatedAt.formatted(.iso8601))
        state.tables["payrollRuns"] = all
        state.tables["payrollChanges", default: []].append(.string(key))
        return detail(id, &state)
    }

    /// Puts a reviewed or approved run back to draft. A repeated key only reads the run.
    static func reopen(_ call: PreviewRequest, _ id: String, _ state: inout PreviewState) -> PreviewReply {
        guard state.features.contains("payroll_reopen") else {
            return .refusal(501, "not_available", "This is not available in the app yet.")
        }
        guard let key = call.key else { return .refusal(400, "validation_error", "A request key is required.") }
        var all = runs(&state)
        guard let index = all.firstIndex(where: { $0["id"].text == id }) else { return missing() }
        if state.tables["payrollChanges", default: []].contains(.string(key)) {
            return detail(id, &state)
        }
        guard ["reviewed", "approved"].contains(all[index]["status"].text), all[index]["archived"] != .bool(true) else {
            let message = "Only a reviewed or approved run can go back to draft."
            return .refusal(409, "conflict", message)
        }
        all[index]["status"] = "draft"
        for field in ["reviewedBy", "reviewedAt", "approvedBy", "approvedAt"] {
            all[index][field] = .null
        }
        state.tables["payrollRuns"] = all
        state.tables["payrollChanges", default: []].append(.string(key))
        return detail(id, &state)
    }

    static func items(_ runID: String, _ state: inout PreviewState) -> [PreviewJSON] {
        let seeded = (701 ... 703).map(PreviewClock.id)
        let staff = PreviewPeople.rows(&state)
        return state.rows("payrollItems-" + runID) {
            guard seeded.contains(runID) else { return [] }
            return staff.prefix(3).enumerated().map { item($0.offset, $0.element, runID) }
        }
    }

    private static func item(_ index: Int, _ person: PreviewJSON, _ runID: String) -> PreviewJSON {
        let gross = 1_850_000 + index * 420_050
        let tax = 120_000 + index * 1000
        let insurance = 90000
        let martyrs = 925
        let employer = 180_000
        let deductions = tax + insurance + martyrs
        var row: [String: PreviewJSON] = [
            "id": .string(PreviewClock.id(Int(runID.suffix(3)).map { $0 * 10 + index } ?? index)),
            "employeeId": person["id"], "employeeName": person["name"], "empCode": person["code"],
            "jobTitle": person["title"], "branch": "Cairo", "paymentMethod": index == 2 ? "cash" : "bank",
            "emailStatus": .string(index == 0 ? "sent" : index == 1 ? "failed" : "pending"),
            "emailedAt": index == 0 ? .string(PreviewClock.instant(-17)) : .null, "note": .null,
        ]
        let amounts = [
            "grossMinor": gross, "incomeTaxMinor": tax, "employeeInsuranceMinor": insurance,
            "employerInsuranceMinor": employer, "martyrsFundMinor": martyrs, "totalDeductionsMinor": deductions,
            "netMinor": gross - deductions, "employerCostMinor": gross + employer,
        ]
        for (key, value) in amounts {
            row[key] = .number(Double(value))
        }
        return .object(row)
    }

    static let amountKeys = [
        "grossMinor", "incomeTaxMinor", "employeeInsuranceMinor", "employerInsuranceMinor", "martyrsFundMinor",
        "totalDeductionsMinor", "netMinor", "employerCostMinor",
    ]

    static func totals(_ items: [PreviewJSON]) -> [String: PreviewJSON] {
        var totals: [String: PreviewJSON] = ["itemCount": .number(Double(items.count))]
        for key in amountKeys {
            totals[key] = .number(items.reduce(0) { $0 + ($1[key].double ?? 0) })
        }
        return totals
    }

    static func profiles(_ state: inout PreviewState) -> [PreviewJSON] {
        let staff = PreviewPeople.rows(&state)
        return state.rows("payrollProfiles") {
            staff.prefix(4).enumerated().map { index, person in
                [
                    "id": .string(PreviewClock.id(760 + index)), "employeeId": person["id"],
                    "enrollmentStatus": index == 3 ? "pending" : "confirmed", "active": true,
                    "baseSalaryMinor": .number(Double(1_800_000 + index * 250_075)), "currency": "EGP",
                    "paymentMethod": "bank", "calcMethod": "monthly", "effectiveFrom": .null,
                    "updatedAt": .string(PreviewClock.instant(-40)),
                ]
            }
        }
    }
}
#endif
