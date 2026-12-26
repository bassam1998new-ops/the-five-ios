import CoreNetwork
import DesignSystem
import Foundation

struct PeopleCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "People")
    }

    /// Replaces each `%@` in order.
    func text(_ key: String, _ values: String...) -> String {
        values.reduce(text(key)) { sentence, value in
            guard let range = sentence.range(of: "%@") else { return sentence }
            return sentence.replacingCharacters(in: range, with: value)
        }
    }

    func day(_ key: String) -> String {
        FiveLocalization.dateOnly(key, language: language) ?? key
    }

    static func key(_ status: PersonStatus) -> String {
        switch status {
        case .active: "active"
        case .onLeave: "on_leave"
        case .offboarded: "offboarded"
        case .other: "other"
        }
    }

    func status(_ status: PersonStatus) -> String {
        text("status.\(Self.key(status))")
    }

    static func badge(_ status: PersonStatus) -> FiveStatusKind {
        switch status {
        case .active: .approved
        case .onLeave: .pending
        case .offboarded, .other: .draft
        }
    }

    func filter(_ filter: PeopleStatusFilter) -> String {
        switch filter {
        case .all: text("list.status.all")
        case .active: status(.active)
        case .offboarded: status(.offboarded)
        }
    }
}
