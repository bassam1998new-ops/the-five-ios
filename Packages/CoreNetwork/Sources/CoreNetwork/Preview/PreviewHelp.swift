#if DEBUG
import Foundation

/// Billing, support and product updates.
enum PreviewHelp {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard let person = call.person else { return nil }
        if call.pieces(after: "/v1/billing") != nil, state.features.contains("billing") {
            return billing(call, person, state)
        }
        if call.path == "/v1/support/tickets", state.features.contains("support") {
            return support(call, person, &state)
        }
        if call.path == "/v1/release-notes", state.features.contains("release_notes") {
            return .success(["notes": .array(notes())])
        }
        return nil
    }

    private static func billing(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: PreviewState
    ) -> PreviewReply? {
        guard PreviewWork.isWide("settings", person, state) else { return PreviewWork.forbidden }
        guard call.method == "GET", let pieces = call.pieces(after: "/v1/billing") else { return nil }
        switch pieces.first {
        case "summary":
            return .success(summary())
        case "invoices" where pieces.count == 1:
            let offset = Int(call.query["offset"] ?? "") ?? 0
            let all = invoices()
            let limit = Int(call.query["limit"] ?? "") ?? 24
            return .success([
                "invoices": .array(Array(all.dropFirst(offset).prefix(limit))), "limit": .number(Double(limit)),
                "offset": .number(Double(offset)), "hasMore": .bool(all.count > offset + limit),
            ])
        case "invoices" where pieces.count == 3 && pieces[2] == "pdf":
            guard invoices().contains(where: { $0["id"].text == pieces[1] && $0["hasPdf"] == true }) else {
                return PreviewWork.missing
            }
            return .file(Data("%PDF-1.4\n% Sample invoice\n".utf8), "application/pdf")
        default: return nil
        }
    }

    private static func summary() -> PreviewJSON {
        [
            "planId": "sample", "planName": "Sample plan", "status": "active", "billingInterval": "month",
            "currency": "EGP", "amountMinor": 150_050, "seatCount": 12, "seatLimit": 25, "dinaUsage": 40,
            "dinaLimit": nil, "renewalDate": .string(PreviewClock.day(20)), "cancelAtPeriodEnd": false,
            "billingNoticeEn": "Billing is managed by your company account.",
            "billingNoticeAr": "تُدار الفوترة من حساب شركتك.",
        ]
    }

    private static func invoices() -> [PreviewJSON] {
        (0 ..< 26).map { index in
            [
                "id": .string(PreviewClock.id(7800 + index)), "invoiceNumber": .string("INV-\(100 - index)"),
                "status": index == 0 ? "open" : "paid", "currency": "EGP", "subtotalMinor": 150_050,
                "discountMinor": 0, "taxMinor": 21007, "totalMinor": 171_057, "periodStart": nil, "periodEnd": nil,
                "dueAt": nil, "paidAt": nil, "issuedAt": .string(PreviewClock.instant(-30 * index - 1)), "memo": nil,
                "hasPdf": .bool(index != 1),
            ]
        }
    }

    private static func support(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply? {
        let seesAll = PreviewWork.reach("settings", person, state) == "all"
        let rows = state.rows("support") { [ticket(PreviewClock.id(7901), PreviewPerson.owner.userID)] }
        if call.method == "GET" {
            let visible = rows.filter { seesAll || $0["reporterId"].text == person.userID }
            let offset = Int(call.query["offset"] ?? "") ?? 0
            return .success([
                "tickets": .array(Array(visible.dropFirst(offset).prefix(50))), "canViewAll": .bool(seesAll),
            ])
        }
        guard PreviewWork.length(call.body["subject"], 3 ... 200), PreviewWork.length(call.body["body"], 5 ... 4000)
        else { return PreviewWork.invalid }
        var row = ticket(PreviewWork.newID(7950, &state).text ?? "", person.userID)
        PreviewWork.apply(call.body, ["subject", "body", "kind", "severity"], to: &row)
        state.tables["support"] = [row] + rows
        return .created(row)
    }

    private static func ticket(_ id: String, _ reporter: String) -> PreviewJSON {
        [
            "id": .string(id), "reporterId": .string(reporter), "assigneeId": nil,
            "subject": "Sample sign-in question", "body": "The sample screen did not open.", "kind": "question",
            "severity": "normal", "status": "open", "attachmentStoragePath": nil, "category": nil,
            "createdAt": .string(PreviewClock.instant(-2)), "updatedAt": .string(PreviewClock.instant(-2)),
        ]
    }

    private static func notes() -> [PreviewJSON] {
        [
            [
                "key": "sample-leave", "tier": "minor", "titleEn": "Sample leave update",
                "titleAr": "تحديث تجريبي للإجازات", "summaryEn": "A sample change to leave requests.",
                "summaryAr": "تغيير تجريبي في طلبات الإجازة.", "categoryEn": "Leave", "categoryAr": "الإجازات",
                "href": "/updates", "releasedAt": .string(PreviewClock.instant(-5)),
            ],
        ]
    }
}
#endif
