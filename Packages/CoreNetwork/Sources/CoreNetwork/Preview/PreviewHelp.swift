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
        if let pieces = call.pieces(after: "/v1/support/tickets"), state.features.contains("support") {
            return pieces.isEmpty ? support(call, person, &state) : thread(call, person, pieces, &state)
        }
        if call.path == "/v1/release-notes", state.features.contains("release_notes") {
            // The website's published updates are for the owner; others get none yet.
            return .success(["notes": .array(person == .owner ? notes() : [])])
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
            return .file(sampleInvoicePDF(), "application/pdf")
        default: return nil
        }
    }

    /// A one-page PDF the system viewer can open.
    static func sampleInvoicePDF() -> Data {
        let text = "BT /F1 18 Tf 72 760 Td (Sample invoice) Tj ET"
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
        let rows = tickets(&state)
        if call.method == "GET" {
            let visible = rows.filter { seesAll || $0["reporterId"].text == person.userID }
            let offset = Int(call.query["offset"] ?? "") ?? 0
            return .success([
                "tickets": .array(Array(visible.dropFirst(offset).prefix(50))), "canViewAll": .bool(seesAll),
            ])
        }
        guard PreviewWork.length(call.body["subject"], 1 ... 160) else {
            return .refusal(400, "validation_error", "Add a short subject.")
        }
        guard PreviewWork.length(call.body["body"], 10 ... 5000) else {
            return .refusal(400, "validation_error", "Describe it in at least 10 characters.")
        }
        var row = ticket(PreviewWork.newID(7950, &state).text ?? "", person.userID)
        PreviewWork.apply(call.body, ["subject", "body", "kind", "severity"], to: &row)
        state.tables["support"] = [row] + rows
        return .created(row)
    }

    private static func tickets(_ state: inout PreviewState) -> [PreviewJSON] {
        state.rows("support") { [ticket(PreviewClock.id(7901), PreviewPerson.owner.userID)] }
    }

    /// The sample case already has an answer from support. Only its reporter reads or replies.
    private static func thread(
        _ call: PreviewRequest, _ person: PreviewPerson, _ pieces: [String], _ state: inout PreviewState
    ) -> PreviewReply? {
        var rows = tickets(&state)
        guard let index = rows.firstIndex(where: {
            $0["id"].text?.lowercased() == pieces[0] && $0["reporterId"].text == person.userID
        }) else { return .refusal(404, "not_found", "This support case was not found.") }
        let table = "support-messages-\(pieces[0])"
        let messages = state.rows(table) {
            pieces[0] == PreviewClock.id(7901).lowercased()
                ? [message(1, "support", "Please try again and tell us what you see.", -1)] : []
        }
        if call.method == "GET", pieces.count == 1 {
            return .success(["ticket": rows[index], "messages": .array(messages)])
        }
        guard call.method == "POST", pieces.dropFirst() == ["replies"] else { return nil }
        let text = call.body["body"].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard (2 ... 5000).contains(text.count) else {
            return .refusal(400, "validation_error", "Write at least two characters, and no more than 5000.")
        }
        let reply = message(messages.count + 2, "you", text, 0)
        state.tables[table] = messages + [reply]
        if ["resolved", "closed"].contains(rows[index]["status"].text) {
            rows[index]["status"] = "open"
            state.tables["support"] = rows
        }
        return .success(["id": reply["id"]])
    }

    private static func message(_ number: Int, _ from: String, _ text: String, _ days: Int) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(7980 + number)), "from": .string(from), "body": .string(text),
            "createdAt": .string(PreviewClock.instant(days)),
        ]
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
