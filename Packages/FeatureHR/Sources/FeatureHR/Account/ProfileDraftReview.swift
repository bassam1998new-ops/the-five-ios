import CoreNetwork
import Foundation

enum ProfileField: String, Hashable {
    case phone, emergencyName, emergencyPhone, preferredName, homeAddress, relationship

    static func fields(for editor: ProfileEditor) -> [Self] {
        switch editor {
        case .phone: [.phone]
        case .emergency: [.emergencyName, .emergencyPhone]
        case .details: [.preferredName, .homeAddress, .relationship]
        }
    }

    var labelKey: String {
        switch self {
        case .phone, .emergencyPhone: "contact.phone"
        case .emergencyName: "emergency.name"
        case .preferredName: "details.preferredName"
        case .homeAddress: "details.homeAddress"
        case .relationship: "details.relationship"
        }
    }

    func normalize(_ value: String) -> String {
        self == .emergencyName ? value.trimmingCharacters(in: .whitespacesAndNewlines) : AccountInput.normalized(value)
    }
}

/// Three-way review of fields the person started editing, the latest server values and their actual edits.
/// The current mobile API has no profile revision precondition; this is an explicit fresh-read review,
/// not a claim that the read and PATCH form an atomic compare-and-swap.
enum ProfileDraftReview {
    typealias Values = [ProfileField: String]

    static func values(_ profile: AccountProfile, editor: ProfileEditor) -> Values {
        let all: Values = [
            .phone: profile.phone ?? "", .emergencyName: profile.emergencyContact?.name ?? "",
            .emergencyPhone: profile.emergencyContact?.phone ?? "", .preferredName: profile.preferredName ?? "",
            .homeAddress: profile.homeAddress ?? "", .relationship: profile.emergencyRelationship ?? "",
        ]
        return Dictionary(uniqueKeysWithValues: ProfileField.fields(for: editor)
            .map { ($0, $0.normalize(all[$0] ?? "")) })
    }

    static func merge(base: Values, draft: Values, latest: Values) -> (draft: Values, conflicts: Values) {
        var rebased: Values = [:]
        var conflicts: Values = [:]
        for (field, current) in latest {
            let original = base[field] ?? ""
            let mine = draft[field] ?? original
            let edited = mine != original
            rebased[field] = edited ? mine : current
            if edited, original != current, mine != current {
                conflicts[field] = current
            }
        }
        return (rebased, conflicts)
    }

    static func change(editor: ProfileEditor, draft: Values, latest: Values) -> ProfileChange? {
        func changed(_ field: ProfileField) -> String? {
            guard let value = draft[field], value != latest[field] else { return nil }
            return value
        }
        switch editor {
        case .phone:
            return changed(.phone).map(ProfileChange.phone)
        case .emergency:
            guard changed(.emergencyName) != nil || changed(.emergencyPhone) != nil else { return nil }
            return .emergencyContact(name: draft[.emergencyName] ?? "", phone: draft[.emergencyPhone] ?? "")
        case .details:
            let details = ProfileDetails(
                preferredName: changed(.preferredName), homeAddress: changed(.homeAddress),
                emergencyRelationship: changed(.relationship)
            )
            return details == ProfileDetails() ? nil : .details(details)
        }
    }
}
