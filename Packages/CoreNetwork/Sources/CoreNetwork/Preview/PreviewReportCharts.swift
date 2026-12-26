#if DEBUG
/// Invented reports. Each part follows the reach the sample person has into its page.
enum PreviewReportCharts {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person, call.method == "GET", call.path == "/v1/reports/charts",
              state.features.contains("report_charts")
        else { return nil }
        func reaches(_ section: String) -> Bool {
            (state.reachChanges[person]?[section] ?? person.reaches[section]) == "all"
        }
        var parts: [String: PreviewJSON] = ["unavailable": .array([])]
        if reaches("fingerprint") {
            parts["attendance"] = attendance
        }
        if reaches("finance") {
            parts["paidPayroll"] = paidPayroll
        }
        if reaches("reports") {
            parts["hiringFunnel"] = funnel
            parts["openRoles"] = openRoles
        }
        return .success(.object(parts))
    }

    private static var attendance: PreviewJSON {
        ["month": "2026-12", "days": .array((1 ... 12).map(day))]
    }

    private static func day(_ number: Int) -> PreviewJSON {
        let present = Double(8 + number % 3)
        let late = Double(number % 3)
        let missing = Double(number % 2)
        let expected: PreviewJSON = number == 4 ? .null : .number(12)
        return [
            "date": .string("2026-12-\(twoDigits(number))"), "present": .number(present), "late": .number(late),
            "missingCheckout": .number(missing), "onLeave": 1, "expected": expected,
        ]
    }

    private static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }

    /// A month with nothing paid has no entry.
    private static var paidPayroll: PreviewJSON {
        let periods: [String] = (1 ... 12).map { "2026-\(twoDigits($0))" }
        let pounds: [PreviewJSON] = periods.indices.filter { $0 != 2 && $0 < 11 }.map { index in
            paidMonth(periods[index], 90_000_000 + index * 1_000_000)
        }
        let dollars: [PreviewJSON] = [paidMonth("2026-10", 1_250_000), paidMonth("2026-11", 1_300_000)]
        return [
            "periods": .array(periods.map { .string($0) }),
            "currencies": [
                ["currency": "EGP", "months": .array(pounds)],
                ["currency": "USD", "months": .array(dollars)],
            ],
        ]
    }

    private static func paidMonth(_ period: String, _ net: Int) -> PreviewJSON {
        let cost = Double(net * 14 / 10)
        return [
            "period": .string(period), "netMinor": .number(Double(net)),
            "employerCostMinor": .number(cost), "payslips": 12,
        ]
    }

    private static var funnel: PreviewJSON {
        let stages: [PreviewJSON] = [
            ["key": "sourced", "label": "Sourced", "count": 24],
            ["key": "screening", "label": "Screening", "count": 11],
            ["key": "interview", "label": "Interview", "count": 6],
            ["key": "offer", "label": "Offer", "count": 2],
            ["key": "hired", "label": "Hired", "count": 1],
        ]
        return ["stages": .array(stages)]
    }

    private static var openRoles: PreviewJSON {
        [
            "total": 5,
            "recruiters": [
                ["id": .string(PreviewClock.id(103)), "name": "Sample Recruiter", "openRoles": 3],
                ["id": .string(PreviewClock.id(101)), "name": "Sample Owner", "openRoles": 2],
            ],
        ]
    }
}
#endif
