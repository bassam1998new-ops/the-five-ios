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
        let days: [PreviewJSON] = (1 ... 12).map { number in
            [
                "date": .string("2026-12-\(number < 10 ? "0" : "")\(number)"),
                "present": .number(Double(8 + number % 3)), "late": .number(Double(number % 3)),
                "missingCheckout": .number(Double(number % 2)), "onLeave": 1,
                "expected": number == 4 ? nil : 12,
            ]
        }
        return ["month": "2026-12", "days": .array(days)]
    }

    /// A month with nothing paid has no entry.
    private static var paidPayroll: PreviewJSON {
        func month(_ period: String, _ net: Int) -> PreviewJSON {
            [
                "period": .string(period), "netMinor": .number(Double(net)),
                "employerCostMinor": .number(Double(net * 14 / 10)), "payslips": 12,
            ]
        }
        let periods = (1 ... 12).map { "2026-\($0 < 10 ? "0" : "")\($0)" }
        let pounds = periods.enumerated().filter { $0.offset != 2 && $0.offset < 11 }
            .map { month($0.element, 90_000_000 + $0.offset * 1_000_000) }
        return [
            "periods": .array(periods.map { .string($0) }),
            "currencies": [
                ["currency": "EGP", "months": .array(pounds)],
                ["currency": "USD", "months": [month("2026-10", 1_250_000), month("2026-11", 1_300_000)]],
            ],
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
