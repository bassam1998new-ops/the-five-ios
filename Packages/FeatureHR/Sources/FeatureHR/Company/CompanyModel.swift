import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class CompanyModel {
    let context: HRFeatureContext
    private(set) var settings = LiveLoad<CompanySettings>()
    let write: SafeWrite<CompanyChange, String>
    var draft: [CompanyField: String] = [:]
    private(set) var errors: [CompanyField: String] = [:]
    /// The values the draft started from.
    private var base: CompanySettings?

    init(context: HRFeatureContext) {
        self.context = context
        write = SafeWrite { [context] change, key in
            await context.managementAPI.updateCompanySettings(context.scope, key: key, change)
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        settings = LiveLoad()
        write.retire()
        draft = [:]
        base = nil
        errors = [:]
        conflicts = []
        needsRefresh = true
        conflictedStamp = nil
    }

    private(set) var conflicts: Set<CompanyField> = []
    private var needsRefresh = true
    private var conflictedStamp: String?

    /// These fields have a web-specific workflow the current mobile PATCH does not represent.
    static func holdReason(_ field: CompanyField) -> String? {
        switch field {
        case .currency: "held.currency"
        case .financialYearStart: "held.year"
        case .emailFromName, .emailReplyTo: "held.sender"
        default: nil
        }
    }

    var canWrite: Bool {
        guard context.isCurrent(), let base, let current = settings.value else { return false }
        return base.canManage && current.canManage && base.stamp == current.stamp
            && !needsRefresh && !settings.isLoading && settings.problem == nil && !write.isSending
    }

    var changes: [CompanyField: String] {
        guard let base, base.canManage else { return [:] }
        return draft.reduce(into: [:]) { result, entry in
            guard Self.holdReason(entry.key) == nil else { return }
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
        guard context.isCurrent(), !write.isSending else { return }
        await context.reportManagementProblem(
            settings.load { [context] in await context.managementAPI.companySettings(context.scope) }
        )
        guard context.isCurrent(), !Task.isCancelled, !settings.isLoading else { return }
        adopt()
    }

    private func adopt() {
        guard let value = settings.value, value.canManage else {
            // A denied read or a read-only grant retires the draft, including an unresolved send.
            base = settings.value
            draft = [:]
            conflicts = []
            errors = [:]
            conflictedStamp = nil
            needsRefresh = true
            write.retire()
            return
        }
        guard settings.problem == nil else { return }
        needsRefresh = value.stamp == conflictedStamp
        if !needsRefresh { conflictedStamp = nil }
        guard value.stamp != base?.stamp || base?.canManage != true else { return }
        let edits = changes
        let previous = base
        // Preserve disjoint edits, but never silently overwrite another writer's change.
        conflicts = Set(edits.compactMap { field, edit in
            guard edit != value[field] else { return nil }
            return conflicts.contains(field) || (previous != nil && previous?[field] != value[field]) ? field : nil
        })
        base = value
        draft = Dictionary(uniqueKeysWithValues: CompanyField.allCases.map { ($0, edits[$0] ?? value[$0]) })
        errors = [:]
    }

    func resolve(_ field: CompanyField, keepMine: Bool) {
        guard canWrite, write.unconfirmedDraft == nil, conflicts.contains(field), let base else { return }
        if !keepMine { draft[field] = base[field] }
        conflicts.remove(field)
        errors[field] = nil
    }

    func save() async {
        guard !write.isSending, !settings.isLoading else { return }
        if write.unconfirmedDraft != nil {
            // Check the current grant before replaying the exact pending request with its original key.
            await load()
        }
        guard canWrite, let base else { return }
        let change: CompanyChange
        if let pending = write.unconfirmedDraft {
            change = pending
        } else {
            let changed = changes
            guard conflicts.isEmpty, !changed.isEmpty else { return }
            errors = Self.validate(changed)
            guard errors.isEmpty else { return }
            change = CompanyChange(values: changed, stamp: base.stamp)
        }
        await write.send(change)
        if write.isSaved {
            await saved()
        } else if let problem = write.problem {
            context.noteEmployeeProblem(problem)
            if problem.kind == .conflict {
                conflictedStamp = change.stamp
                needsRefresh = true
                await load()
            } else if [.denied, .signedOut, .notAvailable, .notFound, .updateRequired].contains(problem.kind) {
                needsRefresh = true
                await load()
            }
        }
    }

    /// A confirmed save makes the draft the new starting point.
    func saved() async {
        draft = [:]
        base = nil
        conflicts = []
        errors = [:]
        conflictedStamp = nil
        needsRefresh = true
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
