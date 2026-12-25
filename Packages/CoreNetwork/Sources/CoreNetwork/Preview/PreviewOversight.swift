#if DEBUG
import Foundation

/// Invented finance totals, report counts and change history. Each needs its feature, because the
/// real server does not offer them yet.
enum PreviewOversight {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person, call.method == "GET" else { return nil }
        let routes = ["/v1/finance/summary": "finance", "/v1/reports": "reports", "/v1/audit": "audit"]
        guard let section = routes[call.path], state.features.contains(section) else { return nil }
        let reach = state.reachChanges[person]?[section] ?? person.reaches[section] ?? "none"
        guard reach == "all" else {
            return .refusal(403, "forbidden", "You do not have access to this.")
        }
        switch section {
        case "finance": return .success(finance(call.query["period"] ?? "2026-12"))
        case "reports": return .success(["reports": .array(reports)])
        default: return audit(call, state)
        }
    }

    /// Only the last paid month has pay; the current one has not been paid yet.
    private static func finance(_ period: String) -> PreviewJSON {
        let paid: [PreviewJSON] = [[
            "currency": "EGP", "payslips": 12, "grossTotalMinor": 123_456_789, "netTotalMinor": 101_000_005,
            "deductionsTotalMinor": 22_456_784, "employerCostTotalMinor": 141_975_307,
        ]]
        return [
            "period": .string(period), "totals": .array(period == "2026-11" ? paid : []),
            "latestPaidPeriod": "2026-11",
        ]
    }

    private static var reports: [PreviewJSON] {
        func report(_ key: String, _ category: String, _ count: PreviewJSON, available: Bool = true) -> PreviewJSON {
            [
                "id": .string("report-" + key), "key": .string(key), "title": .string("Sample " + key),
                "category": .string(category), "recordCount": count, "available": .bool(available),
            ]
        }
        return [
            report("headcount", "people", 12), report("leave_requests", "operations", 34),
            report("payroll_summary", "finance", 8), report("audit_trail", "compliance", nil),
            report("assets", "operations", 0, available: false),
        ]
    }

    private static func audit(_ call: PreviewRequest, _ state: PreviewState) -> PreviewReply {
        let limit = call.query["limit"].flatMap(Int.init) ?? 50
        let offset = call.query["offset"].flatMap(Int.init) ?? 0
        guard (1 ... 100).contains(limit), offset >= 0 else {
            return .refusal(400, "validation_failed", "Check the page size.")
        }
        let rows = entries.filter { row in
            (call.query["entity"].map { row["entity"].text == $0 } ?? true)
                && (call.query["action"].map { row["action"].text == $0 } ?? true)
        }
        let page = rows.dropFirst(offset).prefix(limit)
        return .success([
            "items": .array(Array(page)), "limit": .number(Double(limit)), "offset": .number(Double(offset)),
            "hasMore": .bool(offset + page.count < rows.count),
        ])
    }

    /// Sixty entries, newest first, so there is a second page.
    private static var entries: [PreviewJSON] {
        let kinds = [
            ("payroll.run.review", "payroll_run"), ("employee.archive", "employee"),
            ("leave.type.create", "leave_type"), ("org.update", "org"),
        ]
        return (0 ..< 60).map { number in
            let kind = kinds[number % kinds.count]
            let actor: PreviewJSON = number % 5 == 4 ? nil : .string(PreviewClock.id(102))
            return [
                "id": .string(PreviewClock.id(5000 + number)), "action": .string(kind.0),
                "actorId": actor, "actorRole": nil, "entity": .string(kind.1), "entityId": nil,
                "summary": .string("Sample change \(number + 1)"), "metadata": nil,
                "at": .string(PreviewClock.instant(-number)),
            ]
        }
    }
}
#endif
