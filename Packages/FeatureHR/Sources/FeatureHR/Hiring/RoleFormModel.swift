import CoreNetwork
import Foundation
import Observation

/// Digits typed on an Arabic keyboard count the same as Western ones.
enum HiringInput {
    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func western(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            for base: UInt32 in [0x0660, 0x06F0] where (base ... base + 9).contains(scalar.value) {
                return Unicode.Scalar(scalar.value - base + 48) ?? scalar
            }
            return scalar == "\u{066B}" ? "." : scalar
        }))
    }

    /// Nil when the text is not a plain, non-negative number.
    static func amount(_ text: String) -> Decimal? {
        let value = western(clean(text)).replacingOccurrences(of: ",", with: "")
        guard value.range(of: #"^[0-9]{1,12}(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else {
            return nil
        }
        return Decimal(string: value)
    }
}

@MainActor
@Observable
final class RoleFormModel {
    enum Field: Hashable {
        case title, department, city, seniority, experience, vacancies, salaryMin, salaryMax, skills, deadline
    }

    let original: HiringRole?
    var title: String
    var department: String
    var city: String
    var seniority: String
    var experience: String
    var priority: HiringRole.Priority
    var vacancies: String
    var salaryMin: String
    var salaryMax: String
    /// Separated by commas, in either language.
    var skills: String
    var hasDeadline: Bool
    var deadline: Date
    /// Shown only after a first try to save.
    private(set) var showsErrors = false
    private(set) var isSaved = false
    /// A new role: a lost answer is left for the person to look up.
    let creation = OnceWrite()
    /// A saved role: a lost answer is checked against the role.
    let update: RepeatableWrite
    @ObservationIgnored private weak var owner: RolesModel?

    init(owner: RolesModel, editing role: HiringRole?) {
        self.owner = owner
        original = role
        update = role.map { owner.reviewedWrite($0.id) } ?? RepeatableWrite()
        title = role?.title ?? ""
        department = role?.department ?? ""
        city = role?.city ?? ""
        seniority = role?.seniority ?? ""
        experience = role?.experience ?? ""
        priority = role?.priority ?? .medium
        vacancies = String(role?.vacancies ?? 1)
        salaryMin = role?.salaryMin.map { "\($0)" } ?? ""
        salaryMax = role?.salaryMax.map { "\($0)" } ?? ""
        skills = role?.skills.joined(separator: ", ") ?? ""
        hasDeadline = role?.deadline != nil
        deadline = role?.deadline.flatMap(WorkplaceTime.noon(of:)) ?? Date()
    }

    var isRetired: Bool { owner?.context.isCurrent() != true }

    var isSending: Bool {
        creation.isSending || update.isSending
    }

    var isLocked: Bool {
        creation.isLocked || update.isLocked || update.phase == .found(true)
    }

    /// No second send while the answer is unknown, or once the change is known to be saved.
    var canSave: Bool {
        guard owner?.context.isCurrent() == true, !isSaved, !creation.savedEarlier else { return false }
        if update.phase == .saved, original != nil { return false }
        if let original, update.phase == .found(false) {
            return update.intent == .fields(original, changes)
        }
        return !isLocked
    }

    var skillList: [String] {
        skills.split(whereSeparator: { $0 == "," || $0 == "،" || $0 == "\n" })
            .map { HiringInput.clean(String($0)) }.filter { !$0.isEmpty }
    }

    /// Field to the catalog key that says what is wrong with it.
    var errors: [Field: String] {
        var errors: [Field: String] = [:]
        if HiringInput.clean(title).isEmpty {
            errors[.title] = "form.error.title"
        }
        let limits: [Field: (String, Int)] = [
            .title: (title, 200), .department: (department, 120), .city: (city, 120),
            .seniority: (seniority, 80), .experience: (experience, 80),
        ]
        for (field, entry) in limits where HiringInput.clean(entry.0).count > entry.1 {
            errors[field] = "form.error.tooLong"
        }
        if Int(HiringInput.western(HiringInput.clean(vacancies))).map({ (1 ... 500).contains($0) }) != true {
            errors[.vacancies] = "form.error.vacancies"
        }
        errors.merge(salaryErrors) { first, _ in first }
        if skillList.count > 50 || skillList.contains(where: { $0.count > 60 }) {
            errors[.skills] = "form.error.skills"
        }
        return errors
    }

    private var salaryErrors: [Field: String] {
        var errors: [Field: String] = [:]
        errors[.salaryMin] = salaryError(salaryMin)
        errors[.salaryMax] = salaryError(salaryMax)
        if let low = HiringInput.amount(salaryMin), let high = HiringInput.amount(salaryMax), low > high {
            errors[.salaryMax] = "form.error.salaryOrder"
        }
        return errors
    }

    private func salaryError(_ text: String) -> String? {
        HiringInput.clean(text).isEmpty || HiringInput.amount(text) != nil ? nil : "form.error.number"
    }

    func error(_ field: Field) -> String? {
        showsErrors ? errors[field] : nil
    }

    /// Everything filled in for a new role; only what changed for a saved one.
    var changes: HiringRoleFields {
        var fields = HiringRoleFields()
        let title = HiringInput.clean(title)
        fields.title = title == original?.title ? nil : title
        fields.department = changed(department, original?.department)
        fields.city = changed(city, original?.city)
        fields.seniority = changed(seniority, original?.seniority)
        fields.experience = changed(experience, original?.experience)
        fields.priority = priority == original?.priority ? nil : priority
        let count = Int(HiringInput.western(HiringInput.clean(vacancies)))
        fields.vacancies = count == original?.vacancies ? nil : count
        let low = HiringInput.amount(salaryMin)
        let high = HiringInput.amount(salaryMax)
        fields.salaryMin = low == original?.salaryMin ? nil : low
        fields.salaryMax = high == original?.salaryMax ? nil : high
        fields.skills = skillList == (original?.skills ?? []) ? nil : skillList
        let day = hasDeadline ? WorkplaceTime.day(of: deadline) : nil
        fields.deadline = day == original?.deadline ? nil : day
        fields.removed = removed(salaryMin: low, salaryMax: high, deadline: day)
        return fields
    }

    private func removed(salaryMin: Decimal?, salaryMax: Decimal?, deadline: String?) -> Set<
        HiringRoleFields.Removable
    > {
        var removed: Set<HiringRoleFields.Removable> = []
        if salaryMin == nil, original?.salaryMin != nil {
            removed.insert(.salaryMin)
        }
        if salaryMax == nil, original?.salaryMax != nil {
            removed.insert(.salaryMax)
        }
        if deadline == nil, original?.deadline != nil {
            removed.insert(.deadline)
        }
        return removed
    }

    private func changed(_ text: String, _ saved: String?) -> String? {
        let value = HiringInput.clean(text)
        return value == (saved ?? "") ? nil : value
    }

    var hasChanges: Bool {
        original == nil || changes != HiringRoleFields()
    }

    func save() async {
        showsErrors = true
        guard errors.isEmpty, hasChanges, canSave, let owner else { return }
        let fields = changes
        guard let original else { return await create(fields, owner) }
        let id = original.id
        let result: Result<HiringRole, APIProblem>? = await update.run(
            owner.context, intent: .fields(original, fields), retryReview: { [weak owner] in
                await owner?.reviewRole(original) ?? .failure(APIProblem(.denied))
            }, send: { [weak owner] key in
                guard let owner else { return .failure(APIProblem(.denied)) }
                return await owner.api.updateHiringRole(owner.scope, key: key, id: id, fields)
            }, check: { [weak owner] in
                await owner?.check(id) { fields.isApplied(to: $0) } ?? .failure(APIProblem(.denied))
            }
        )
        switch result {
        case let .success(role):
            isSaved = true
            await owner.refresh(role.id)
        case let .failure(problem):
            await owner.tell(problem)
            if [.notFound, .conflict].contains(problem.kind) {
                await owner.refresh(id)
            }
        case nil:
            break
        }
    }

    private func create(_ fields: HiringRoleFields, _ owner: RolesModel) async {
        let role = await creation.runReviewed(owner.context, reload: owner.reload) { key in
            await owner.api.createHiringRole(owner.scope, key: key, fields)
        }
        isSaved = role != nil
        // The session was told already; only the screen is left to clear.
        if let problem = creation.problem {
            await owner.forget(problem)
        }
    }

    /// A new edit makes an earlier answer out of date.
    func edited() {
        if !creation.isLocked, !creation.savedEarlier {
            creation.clear()
        }
        update.edited()
    }
}
