import CoreNetwork
import Foundation

/// The three fields the server lets an editor change, as typed.
public struct PersonDraft: Equatable, Sendable {
    public enum Field: String, Sendable, CaseIterable {
        case phone
        case jobTitle
        case department
    }

    public var phone = ""
    public var jobTitle = ""
    public var department = ""

    public init() {}

    public init(_ person: PersonRecord) {
        phone = person.phone ?? ""
        jobTitle = person.title ?? ""
        department = person.department ?? ""
    }

    public subscript(field: Field) -> String {
        get {
            switch field {
            case .phone: phone
            case .jobTitle: jobTitle
            case .department: department
            }
        }
        set {
            switch field {
            case .phone: phone = newValue
            case .jobTitle: jobTitle = newValue
            case .department: department = newValue
            }
        }
    }

    /// A phone number typed on an Arabic keyboard becomes `0-9`.
    private func value(_ field: Field) -> String {
        field == .phone
            ? AccountInput.normalized(self[field])
            : self[field].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Only what differs from `original`. Nil when nothing does.
    public func change(from original: PersonDraft) -> PersonChange? {
        func changed(_ field: Field) -> String? {
            let new = value(field)
            return new == original.value(field) ? nil : new
        }
        let change = PersonChange(
            phone: changed(.phone), jobTitle: changed(.jobTitle), department: changed(.department)
        )
        return change == PersonChange() ? nil : change
    }

    /// The copy key of what is wrong with a changed field. An untouched value is the server's own.
    public func error(_ field: Field, from original: PersonDraft) -> String? {
        let value = value(field)
        guard !value.isEmpty, value != original.value(field) else { return nil }
        switch field {
        case .phone: return Self.phoneError(value)
        case .jobTitle, .department: return value.utf16.count > 120 ? "error.textLong" : nil
        }
    }

    static func phoneError(_ value: String) -> String? {
        if value.utf16.count > 40 {
            return "error.phoneLong"
        }
        let allowed = "0123456789+()-. "
        guard value.allSatisfy(allowed.contains) else { return "error.phoneChars" }
        let compact = value.filter { !" -().".contains($0) }
        let digits = compact.hasPrefix("+") ? compact.dropFirst() : compact[...]
        guard digits.allSatisfy(\.isNumber) else { return "error.phoneChars" }
        return (7 ... 15).contains(digits.count) ? nil : "error.phone"
    }
}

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
