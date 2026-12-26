#if DEBUG
import Foundation

/// Invented payslips. Each sample employee sees only their own.
enum PreviewPayslips {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/payslips/me"), let person = call.person else { return nil }
        let own = person.employeeID == nil ? [] : payslips(person)
        if pieces.isEmpty {
            return .success(["payslips": .array(own.map(summary))])
        }
        guard let payslip = own.first(where: { $0["id"].text?.lowercased() == pieces[0] }) else {
            return .refusal(404, "not_found", "This payslip was not found.")
        }
        if pieces.count == 2, pieces[1] == "problem" {
            return problem(call, pieces[0], isOlder: payslip == own.last, &state)
        }
        guard call.method == "GET" else { return nil }
        if pieces.count == 1 {
            return .success(payslip)
        }
        guard state.features.contains("payslip_pdf") else {
            return .refusal(501, "not_available", "This is not available in the app yet.")
        }
        return .file(samplePDF("Sample payslip \(payslip["period"].text ?? "")"), "application/pdf")
    }

    /// The older sample payslip already has an answered question.
    private static func problem(
        _ call: PreviewRequest, _ id: String, isOlder: Bool, _ state: inout PreviewState
    ) -> PreviewReply {
        let table = "payslip-problem-\(id)"
        var report = state.rows(table) { isOlder ? [answered] : [unasked] }.first ?? unasked
        if call.method == "GET" {
            return .success(report)
        }
        guard let category = call.body["category"].text, let text = call.body["message"].text, !text.isEmpty,
              text.count <= 500
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        if report["requestId"] == .null {
            report["requestId"] = .string(PreviewClock.id(900))
        }
        report["status"] = "pending"
        report["category"] = .string(category)
        report["messages"] = .array(report["messages"].items + [message("ask", text, 0)])
        state.tables[table] = [report]
        return .success(["requestId": report["requestId"]])
    }

    private static let unasked: PreviewJSON = [
        "requestId": nil, "status": nil, "category": nil, "canAsk": true, "messages": [],
    ]

    private static var answered: PreviewJSON {
        [
            "requestId": .string(PreviewClock.id(901)), "status": "done", "category": "deduction", "canAsk": true,
            "messages": [
                message("ask", "What is the tax line?", -20),
                message("resolve", "It is this month's income tax.", -19),
            ],
        ]
    }

    private static func message(_ action: String, _ text: String, _ days: Int) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(910 - days)), "action": .string(action), "message": .string(text),
            "at": .string(PreviewClock.instant(days)),
        ]
    }

    /// A one-page PDF the system viewer can open.
    private static func samplePDF(_ title: String) -> Data {
        let text = "BT /F1 18 Tf 72 760 Td (\(title)) Tj ET"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R "
                + "/Resources << /Font << /F1 5 0 R >> >> >>",
            "<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ]
        var file = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let table = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        file += offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n"
        return Data(file.utf8)
    }

    private static func summary(_ payslip: PreviewJSON) -> PreviewJSON {
        [
            "id": payslip["id"], "period": payslip["period"], "currency": payslip["currency"],
            "net": payslip["net"], "paidAt": payslip["paidAt"],
        ]
    }

    private static func line(_ label: String, _ arabic: String, _ amount: Double) -> PreviewJSON {
        ["label": .string(label), "labelAr": .string(arabic), "amount": .number(amount)]
    }

    private static func payslips(_ person: PreviewPerson) -> [PreviewJSON] {
        [1, 2].map { back in
            let period = String(PreviewClock.day(-30 * back).prefix(7))
            return [
                "id": .string(PreviewClock.id(800 + person.number * 10 + back)), "period": .string(period),
                "currency": "EGP", "net": 10350.5, "paidAt": back == 1 ? nil : .string(PreviewClock.instant(-25)),
                "employeeName": .string(person.name), "companyName": "Sample Company", "paymentMethod": "bank",
                "account": "····1234",
                "earnings": [
                    line("Basic salary", "الراتب الأساسي", 11000), line("Allowance", "بدل", 800),
                ],
                "deductions": [
                    line("Insurance", "التأمينات", 1000), line("Tax", "الضريبة", 449.5),
                ],
                "totalEarnings": 11800, "totalDeductions": 1449.5,
            ]
        }
    }
}
#endif
