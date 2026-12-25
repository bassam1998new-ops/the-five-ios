import CoreNetwork
import Foundation
import Observation

/// The edit form of one candidate. Only what was changed is sent.
@MainActor
@Observable
final class CandidateEditModel: Identifiable {
    enum Field: Hashable {
        case name, currentSalary, expectedSalary
    }

    nonisolated let id: UUID
    let original: HiringCandidate
    let canEditPay: Bool
    var name: String
    var title: String
    var company: String
    var experience: String
    var city: String
    var email: String
    var phone: String
    var noticePeriod: String
    /// Separated by commas, in either language.
    var skills: String
    var isWarm: Bool
    var currentSalary: String
    var expectedSalary: String
    /// Shown only after a first try to save.
    private(set) var showsErrors = false
    let write: SafeWrite<CandidateEdit, UUID>
    @ObservationIgnored private let parent: CandidatesModel

    init(candidates: CandidatesModel, candidate: HiringCandidate, canEditPay: Bool) {
        parent = candidates
        id = candidate.id
        original = candidate
        self.canEditPay = canEditPay
        name = candidate.name
        title = candidate.title ?? ""
        company = candidate.company ?? ""
        experience = candidate.experience ?? ""
        city = candidate.city ?? ""
        email = candidate.email ?? ""
        phone = candidate.phone ?? ""
        noticePeriod = candidate.noticePeriod ?? ""
        skills = candidate.skills.joined(separator: ", ")
        isWarm = candidate.isWarm
        currentSalary = candidate.currentSalary.map { "\($0)" } ?? ""
        expectedSalary = candidate.expectedSalary.map { "\($0)" } ?? ""
        let api = candidates.api
        let scope = candidates.scope
        write = SafeWrite { draft, key in await api.updateCandidate(scope, key: key, draft) }
    }

    var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    /// Field to the catalog key that says what is wrong with it.
    var errors: [Field: String] {
        var errors: [Field: String] = [:]
        if HiringInput.clean(name).isEmpty {
            errors[.name] = "edit.error.name"
        }
        if canEditPay {
            for (field, text) in [(Field.currentSalary, currentSalary), (.expectedSalary, expectedSalary)] {
                if !HiringInput.clean(text).isEmpty, HiringInput.amount(text) == nil {
                    errors[field] = "form.error.number"
                }
            }
        }
        return errors
    }

    func error(_ field: Field) -> String? {
        showsErrors ? errors[field] : nil
    }

    var changes: CandidateEdit {
        var edit = CandidateEdit(candidateID: original.id)
        edit.name = changed(name, original.name)
        edit.title = changed(title, original.title)
        edit.company = changed(company, original.company)
        edit.experience = changed(experience, original.experience)
        edit.city = changed(city, original.city)
        edit.email = changed(email, original.email)
        edit.phone = changed(phone, original.phone)
        edit.noticePeriod = changed(noticePeriod, original.noticePeriod)
        let list = skills.split(whereSeparator: { $0 == "," || $0 == "،" || $0 == "\n" })
            .map { HiringInput.clean(String($0)) }.filter { !$0.isEmpty }
        edit.skills = list == original.skills ? nil : list
        edit.isWarm = isWarm == original.isWarm ? nil : isWarm
        if canEditPay {
            (edit.currentSalary, edit.expectedSalary) = (
                amount(currentSalary, original.currentSalary), amount(expectedSalary, original.expectedSalary)
            )
            if HiringInput.clean(currentSalary).isEmpty, original.currentSalary != nil {
                edit.removed.insert(.currentSalary)
            }
            if HiringInput.clean(expectedSalary).isEmpty, original.expectedSalary != nil {
                edit.removed.insert(.expectedSalary)
            }
        }
        return edit
    }

    private func changed(_ text: String, _ saved: String?) -> String? {
        let value = HiringInput.clean(text)
        return value == (saved ?? "") ? nil : value
    }

    private func amount(_ text: String, _ saved: Decimal?) -> Decimal? {
        let value = HiringInput.amount(text)
        return value == saved ? nil : value
    }

    var hasChanges: Bool {
        changes != CandidateEdit(candidateID: original.id)
    }

    func save() async {
        showsErrors = true
        guard errors.isEmpty, write.unconfirmedDraft != nil || hasChanges else { return }
        await write.send(write.unconfirmedDraft ?? changes)
        if write.isSaved {
            await reload()
        } else if let problem = write.problem {
            await parent.tell(problem)
        }
    }

    /// Shows the saved values behind the form.
    func reload() async {
        await parent.reloadAfterChange(original.id)
    }

    /// A new edit makes an earlier refusal out of date.
    func edited() {
        write.clear()
    }
}
