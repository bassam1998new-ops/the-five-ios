#if DEBUG
import Foundation

enum PreviewCompany {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("company"), call.path == "/v1/company/settings", let person = call.person
        else { return nil }
        guard PreviewWork.isWide("settings", person, state) else { return PreviewWork.forbidden }
        var row = state.rows("company") { [seed()] }.first ?? seed()
        guard call.method == "PATCH" else { return .success(row) }
        guard call.key != nil else { return PreviewWork.invalid }
        if let expected = call.body["expectedUpdatedAt"].text, expected != row["updatedAt"].text {
            return PreviewWork.stale
        }
        guard case let .object(fields) = call.body else { return PreviewWork.invalid }
        for (name, value) in fields where name != "expectedUpdatedAt" {
            // An email or a country is either well formed or `null`; an empty text is refused.
            if value == "", ["name", "currency", "country", "email", "emailReplyTo"].contains(name) {
                return PreviewWork.invalid
            }
            if value == .null, CompanyField(rawValue: name)?.isClearable != true {
                return PreviewWork.invalid
            }
            row[name] = value == "" ? .null : value
        }
        guard PreviewWork.length(row["name"], 1 ... 200) else { return PreviewWork.invalid }
        row["updatedAt"] = PreviewWork.stamp(&state)
        state.tables["company"] = [row]
        return .success(row)
    }

    private static func seed() -> PreviewJSON {
        let sender = "hello"
        return [
            "id": .string(PreviewAccounts.organizationID), "name": "Sample Company",
            "legalName": "Sample Company LLC", "legalNameAr": "شركة تجريبية", "industry": "Software",
            "country": "Egypt", "currency": "EGP", "email": .string("\(sender)@example.invalid"), "emailFromName": nil,
            "emailReplyTo": nil, "phone": "0100000000", "address": nil, "addressEn": "1 Sample Street",
            "addressAr": nil, "cityAr": nil, "taxId": nil, "regNo": nil, "financialYearStart": "01-01",
            "logoUrl": nil, "teamSize": "11-50", "slug": "sample", "status": "active",
            "updatedAt": "2030-01-01T00:00:00Z", "createdAt": "2030-01-01T00:00:00Z", "canManage": true,
        ]
    }
}
#endif
