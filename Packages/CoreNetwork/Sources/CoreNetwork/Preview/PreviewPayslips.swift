#if DEBUG
import Foundation

/// Invented payslips. Each sample employee sees only their own.
enum PreviewPayslips {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person else { return nil }
        if let pieces = call.pieces(after: "/v1/payslips/questions") {
            return PreviewPayslipQuestions.handle(call, pieces: pieces, person: person, state: &state)
        }
        guard let pieces = call.pieces(after: "/v1/payslips/me") else { return nil }
        // An issued item is stable within this synthetic server, including its original paid timestamp.
        let own = person.employeeID == nil ? [] : state.rows("issued-payslips-\(person.rawValue)") { payslips(person) }
        if pieces.isEmpty {
            return .success(["payslips": .array(own.map(summary))])
        }
        guard let payslip = own.first(where: { $0["id"].text?.lowercased() == pieces[0] }) else {
            return .refusal(404, "not_found", "This payslip was not found.")
        }
        if pieces.count == 2, pieces[1] == "problem" {
            return problem(call, pieces[0], person: person, isOlder: payslip == own.last, &state)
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
        _ call: PreviewRequest, _ id: String, person: PreviewPerson, isOlder: Bool, _ state: inout PreviewState
    ) -> PreviewReply {
        let table = problemTable(id)
        var report = state.rows(table) {
            isOlder ? [answered(person: person, itemID: id)] : [unasked]
        }.first ?? unasked
        if call.method == "GET" {
            return .success(report)
        }
        guard let category = call.body["category"].text, let text = call.body["message"].text, !text.isEmpty,
              text.count <= 500
        else { return .refusal(400, "validation_error", "Invalid request body.") }
        guard let key = call.key, UUID(uuidString: key) != nil else {
            return .refusal(400, "validation_error", "An operation key is required.")
        }
        if report["requestId"] == .null {
            report["requestId"] = .string(requestID(person: person, itemID: id))
        }
        report["status"] = "pending"
        report["category"] = .string(category)
        report["messages"] = .array(report["messages"].items + [message("ask", text, 0, id: key)])
        state.tables[table] = [report]
        if let request = report["requestId"].text {
            for recipient in [PreviewPerson.owner, .office] {
                guard recipient != person, PreviewPayslipQuestions.canManage(recipient, state) else { continue }
                PreviewNotifications.append(
                    to: recipient, title: "Sample payslip question", link: "/requests/payroll/\(request)", state: &state
                )
            }
        }
        return .success(["requestId": report["requestId"]])
    }

    private static let unasked: PreviewJSON = [
        "requestId": nil, "status": nil, "category": nil, "canAsk": true, "messages": [],
    ]

    private static func answered(person: PreviewPerson, itemID: String) -> PreviewJSON {
        [
            "requestId": .string(requestID(person: person, itemID: itemID)), "status": "done", "category": "deduction",
            "canAsk": true,
            "messages": [
                message("ask", "What is the tax line?", -20, id: PreviewClock.id(10000 + person.number * 10 + 1)),
                message(
                    "resolve",
                    "It is this month's income tax.",
                    -19,
                    id: PreviewClock.id(10000 + person.number * 10 + 2)
                ),
            ],
        ]
    }

    static func message(_ action: String, _ text: String, _ days: Int, id: String) -> PreviewJSON {
        [
            "id": .string(id), "action": .string(action), "message": .string(text),
            "at": .string(PreviewClock.instant(days)),
        ]
    }

    static func problemTable(_ itemID: String) -> String {
        "payslip-problem-\(itemID)"
    }

    /// Distinct from the item UUID and from every other invented employee request.
    private static func requestID(person: PreviewPerson, itemID: String) -> String {
        let back = itemID.hasSuffix("2") ? 2 : 1
        let sequence = 10000 + person.number * 10 + back
        return String(format: "%06X00-0000-4000-8000-%012d", sequence, sequence).lowercased()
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

    static func payslips(_ person: PreviewPerson) -> [PreviewJSON] {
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
