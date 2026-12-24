#if DEBUG
import Foundation

/// Invented payslips. Each sample employee sees only their own.
enum PreviewPayslips {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/payslips/me"), let person = call.person, call.method == "GET"
        else { return nil }
        let own = person.employeeID == nil ? [] : payslips(person)
        if pieces.isEmpty {
            return .success(["payslips": .array(own.map(summary))])
        }
        guard let payslip = own.first(where: { $0["id"].text?.lowercased() == pieces[0] }) else {
            return .refusal(404, "not_found", "This payslip was not found.")
        }
        if pieces.count == 1 {
            return .success(payslip)
        }
        guard state.features.contains("payslip_pdf") else {
            return .refusal(501, "not_available", "This is not available in the app yet.")
        }
        return .success([
            "signedUrl": "https://example.invalid/sample/payslip.pdf", "expiresInSeconds": 60,
            "filename": "payslip.pdf",
        ])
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
