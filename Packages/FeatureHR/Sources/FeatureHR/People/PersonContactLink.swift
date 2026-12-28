import Foundation

/// Addresses the system can open. Anything that does not look right gets no button.
enum PersonContactLink {
    static func call(_ phone: String) -> URL? {
        let dialled = phone.filter { "0123456789+".contains($0) }
        guard dialled.filter(\.isNumber).count >= 3 else { return nil }
        return URL(string: "tel:\(dialled)")
    }

    static func email(_ address: String) -> URL? {
        let pattern = #"^[^@\s?&#/]+@[^@\s?&#/]+\.[^@\s?&#/]+$"#
        guard address.range(of: pattern, options: .regularExpression) != nil else { return nil }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        return parts.url
    }
}
