import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class CompanyModel {
    let context: HRFeatureContext
    let settings = LiveLoad<CompanySettings>()
    let write: SafeWrite<CompanyChange, String>
    var draft: [CompanyField: String] = [:]
    private(set) var errors: [CompanyField: String] = [:]
    /// The values the draft started from.
    private var base: CompanySettings?

    init(context: HRFeatureContext) {
        self.context = context
        write = SafeWrite { [context] change, key in
            await context.api.updateCompanySettings(context.scope, key: key, change)
        }
    }

    var changes: [CompanyField: String] {
        guard let base else { return [:] }
        return draft.reduce(into: [:]) { result, entry in
            let value = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if value != base[entry.key] {
                result[entry.key] = value
            }
        }
    }

    /// The field's own message: what the form found, else what the server said.
    func error(_ field: CompanyField) -> (key: String?, message: String?) {
        (errors[field], write.problem?.fields[field.rawValue])
    }

    func load() async {
        await context.noteEmployeeProblem(
            settings.load { [context] in await context.api.companySettings(context.scope) }
        )
        adopt()
    }

    /// Takes the newest values unless the person has unsaved edits to the same version.
    private func adopt() {
        guard let value = settings.value else {
            base = nil
            draft = [:]
            return
        }
        guard value.stamp != base?.stamp else { return }
        let edits = changes
        base = value
        draft = Dictionary(uniqueKeysWithValues: CompanyField.allCases.map { ($0, edits[$0] ?? value[$0]) })
    }

    func save() async {
        guard let base, !changes.isEmpty || write.unconfirmedDraft != nil else { return }
        let changed = changes
        errors = Self.validate(changed)
        guard errors.isEmpty else { return }
        let change = write.unconfirmedDraft ?? CompanyChange(values: changed, stamp: base.stamp)
        await write.send(change)
        if write.isSaved {
            await saved()
        } else if let problem = write.problem {
            context.noteEmployeeProblem(problem)
            if problem.kind == .conflict {
                // Their edits stay, now compared with the newer version.
                await load()
            }
        }
    }

    /// A confirmed save makes the draft the new starting point.
    func saved() async {
        draft = [:]
        base = nil
        await load()
    }

    static func validate(_ values: [CompanyField: String]) -> [CompanyField: String] {
        values.reduce(into: [:]) { errors, entry in
            if let key = problem(entry.key, entry.value) {
                errors[entry.key] = key
            }
        }
    }

    private static func problem(_ field: CompanyField, _ value: String) -> String? {
        let length = value.utf16.count
        if length > limit(field) {
            return "error.tooLong"
        }
        if value.isEmpty, field.isClearable {
            return nil
        }
        switch field {
        case .name: return value.isEmpty ? "error.required" : nil
        case .currency: return length < 3 ? "error.currency" : nil
        case .country: return length < 2 ? "error.country" : nil
        case .email, .emailReplyTo:
            return value.wholeMatch(of: #/[^@\s]+@[^@\s]+\.[A-Za-z]{2,}/#) == nil ? "error.email" : nil
        case .financialYearStart:
            return ServerDate.isDay("2001-\(value)") ? nil : "error.year"
        default: return nil
        }
    }

    private static func limit(_ field: CompanyField) -> Int {
        switch field {
        case .name, .legalName, .legalNameAr: 200
        case .industry, .emailFromName, .cityAr: 120
        case .email, .emailReplyTo: 254
        case .address, .addressEn, .addressAr: 400
        case .taxId, .regNo: 80
        case .country, .teamSize: 64
        case .phone: 40
        case .currency: 8
        case .financialYearStart: 5
        }
    }
}
