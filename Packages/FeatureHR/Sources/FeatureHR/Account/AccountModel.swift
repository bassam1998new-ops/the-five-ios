import CoreAuth
import CoreNetwork
import Foundation
import Observation

enum OwnProfileState: Equatable, Sendable {
    case linked(AccountProfile)
    /// Signed in without an employee record. Only the account parts of the page apply.
    case unlinked
}

enum ProfileEditor: String, Identifiable {
    case phone
    case emergency
    case details

    var id: String {
        rawValue
    }
}

struct EmergencyDraft: Equatable {
    var name = ""
    var phone = ""
}

struct DetailsDraft: Equatable {
    var preferredName = ""
    var homeAddress = ""
    var relationship = ""

    init(_ profile: AccountProfile? = nil) {
        preferredName = profile?.preferredName ?? ""
        homeAddress = profile?.homeAddress ?? ""
        relationship = profile?.emergencyRelationship ?? ""
    }
}

@MainActor
@Observable
final class AccountModel {
    let profile = LiveLoad<OwnProfileState>()
    let phoneWrite: SafeWrite<ProfileChange, ProfileReceipt>
    let contactWrite: SafeWrite<ProfileChange, ProfileReceipt>
    let detailsWrite: SafeWrite<ProfileChange, ProfileReceipt>
    var editor: ProfileEditor?
    var phoneDraft = ""
    var emergencyDraft = EmergencyDraft()
    var detailsDraft = DetailsDraft()
    /// Catalog keys for what is wrong with a field.
    private(set) var phoneError: String?
    private(set) var nameError: String?
    /// Catalog key of the last confirmed change.
    private(set) var notice: String?

    private(set) var isReviewing = false
    private(set) var conflictValues: ProfileDraftReview.Values = [:]
    private var baseline: ProfileDraftReview.Values = [:]
    @ObservationIgnored private let linkedEmployeeID: UUID?
    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(
        api: LiveAPI, scope: SessionScope, linkedEmployeeID: UUID?, report: @escaping @MainActor (APIProblem) -> Void
    ) {
        self.linkedEmployeeID = linkedEmployeeID
        self.api = api
        self.scope = scope
        self.report = report
        let write: @MainActor (ProfileChange, UUID) async -> Result<ProfileReceipt, APIProblem> = { change, key in
            let result = await api.updateProfile(scope, key: key, change: change)
            if case let .failure(problem) = result, problem.affectsAccount {
                report(problem)
            }
            return result
        }
        phoneWrite = SafeWrite(write)
        contactWrite = SafeWrite(write)
        detailsWrite = SafeWrite(write)
    }

    var linked: AccountProfile? {
        if case let .linked(value) = profile.value {
            return value
        }
        return nil
    }

    private var writes: [SafeWrite<ProfileChange, ProfileReceipt>] {
        [phoneWrite, contactWrite, detailsWrite]
    }

    var isWriting: Bool {
        writes.contains { $0.isSending }
    }

    var isBusy: Bool {
        isReviewing || isWriting || profile.isLoading
    }

    func write(for target: ProfileEditor) -> SafeWrite<ProfileChange, ProfileReceipt> {
        switch target {
        case .phone: phoneWrite
        case .emergency: contactWrite
        case .details: detailsWrite
        }
    }

    func canEdit(_ target: ProfileEditor) -> Bool {
        linked != nil && profile.problem == nil && !profile.isLoading && !isReviewing && !isWriting
            && (!writes.contains { $0.unconfirmedDraft != nil } || write(for: target).unconfirmedDraft != nil)
    }

    func load() async {
        guard !isReviewing, !isWriting else { return }
        _ = await refreshProfile()
    }

    /// An admitted limited Work Space has no employee link. It never asks for personal records.
    private func refreshProfile() async -> Bool {
        guard linkedEmployeeID != nil else {
            retireEdits()
            profile.replace(.unlinked)
            return false
        }
        let problem = await profile.load {
            switch await api.ownProfile(scope) {
            case let .success(value): .success(.linked(value))
            // A formerly verified link that is now missing needs a fresh authority record,
            // not an inferred unlinked/limited personal space.
            case let .failure(problem) where problem.kind == .notFound: .failure(APIProblem(.denied))
            case let .failure(problem): .failure(problem)
            }
        }
        if let problem, problem.affectsAccount {
            retireEdits()
            if problem.kind == .updateRequired {
                await profile.load(fresh: true) { .failure(problem) }
            }
            report(problem)
        }
        return profile.problem == nil && !profile.isLoading && linked != nil && !Task.isCancelled
    }

    /// Opening a form never drops a change that is still waiting to be checked.
    func edit(_ next: ProfileEditor) {
        guard canEdit(next), let linked else { return }
        notice = nil
        phoneError = nil
        nameError = nil
        if write(for: next).unconfirmedDraft == nil {
            write(for: next).clear()
            baseline = ProfileDraftReview.values(linked, editor: next)
            setDraft(baseline, for: next)
            conflictValues = [:]
        }
        editor = next
    }

    func savePhone() async { await save(.phone) }
    func saveEmergencyContact() async { await save(.emergency) }
    func saveDetails() async { await save(.details) }

    /// Review fresh server values before a new PATCH. An unedited field is never sent,
    /// even if it changed elsewhere since the sheet opened.
    private func save(_ target: ProfileEditor) async {
        guard editor == target, linkedEmployeeID != nil, !isBusy,
              !writes.contains(where: { $0.unconfirmedDraft != nil }),
              conflictValues.isEmpty, valid(target)
        else { return }
        isReviewing = true
        defer { isReviewing = false }
        guard await refreshProfile(), let linked, editor == target else { return }
        let latest = ProfileDraftReview.values(linked, editor: target)
        let review = ProfileDraftReview.merge(base: baseline, draft: draft(for: target), latest: latest)
        baseline = latest
        setDraft(review.draft, for: target)
        conflictValues = review.conflicts
        guard conflictValues.isEmpty, valid(target) else { return }
        guard let change = ProfileDraftReview.change(editor: target, draft: review.draft, latest: latest) else {
            editor = nil
            return
        }
        await write(for: target).send(change)
        await finish(target)
    }

    /// A lost response is checked only with the original payload/key after a current access read.
    func retry(_ target: ProfileEditor) async {
        guard write(for: target).unconfirmedDraft != nil, !isBusy else { return }
        isReviewing = true
        defer { isReviewing = false }
        guard await refreshProfile(), write(for: target).unconfirmedDraft != nil else { return }
        await write(for: target).retry()
        await finish(target)
    }

    func resolve(_ field: ProfileField, keepMine: Bool) {
        guard !isBusy, let editor, let current = conflictValues[field] else { return }
        if !keepMine {
            var values = draft(for: editor)
            values[field] = current
            setDraft(values, for: editor)
        }
        conflictValues[field] = nil
    }

    func editedValue(_ field: ProfileField, in target: ProfileEditor) -> String {
        draft(for: target)[field] ?? ""
    }

    private func draft(for target: ProfileEditor) -> ProfileDraftReview.Values {
        let all: ProfileDraftReview.Values = [
            .phone: phoneDraft, .emergencyName: emergencyDraft.name, .emergencyPhone: emergencyDraft.phone,
            .preferredName: detailsDraft.preferredName, .homeAddress: detailsDraft.homeAddress,
            .relationship: detailsDraft.relationship,
        ]
        return Dictionary(uniqueKeysWithValues: ProfileField.fields(for: target)
            .map { ($0, $0.normalize(all[$0] ?? "")) })
    }

    private func setDraft(_ values: ProfileDraftReview.Values, for target: ProfileEditor) {
        switch target {
        case .phone: phoneDraft = values[.phone] ?? ""
        case .emergency:
            emergencyDraft = EmergencyDraft(name: values[.emergencyName] ?? "", phone: values[.emergencyPhone] ?? "")
        case .details:
            detailsDraft.preferredName = values[.preferredName] ?? ""
            detailsDraft.homeAddress = values[.homeAddress] ?? ""
            detailsDraft.relationship = values[.relationship] ?? ""
        }
    }

    private func valid(_ target: ProfileEditor) -> Bool {
        phoneError = nil
        nameError = nil
        let values = draft(for: target)
        switch target {
        case .phone:
            phoneError = AccountInput.isPhone(values[.phone] ?? "") ? nil : "phone.invalid"
        case .emergency:
            nameError = AccountInput.isName(values[.emergencyName] ?? "") ? nil : "emergency.invalidName"
            phoneError = AccountInput.isPhone(values[.emergencyPhone] ?? "") ? nil : "emergency.invalidPhone"
        case .details: break
        }
        return phoneError == nil && nameError == nil
    }

    private func finish(_ target: ProfileEditor) async {
        let write = write(for: target)
        guard await api.accountScopeIsCurrent(scope) else {
            retireEdits()
            if !Task.isCancelled {
                await profile.load(fresh: true) { .failure(APIProblem(.signedOut)) }
                report(APIProblem(.signedOut))
            }
            return
        }
        if write.isSaved {
            await saved("\(target.rawValue).done")
        } else if let problem = write.problem, problem.affectsAccount || problem.kind == .notFound {
            _ = await refreshProfile()
        }
    }

    /// The confirmed receipt and current account, not a stale draft, decide the notice.
    func saved(_ noticeKey: String) async {
        editor = nil
        conflictValues = [:]
        baseline = [:]
        _ = await refreshProfile()
        if await api.accountScopeIsCurrent(scope), linked != nil, profile.problem?.affectsAccount != true {
            notice = noticeKey
        }
    }

    private func retireEdits() {
        writes.forEach { $0.retire() }
        editor = nil
        notice = nil
        conflictValues = [:]
        baseline = [:]
        phoneDraft = ""
        emergencyDraft = EmergencyDraft()
        detailsDraft = DetailsDraft()
        phoneError = nil
        nameError = nil
    }
}

extension APIProblem {
    /// Answers the shell must hear about, because they change what the whole app may show.
    var affectsAccount: Bool {
        kind == .signedOut || kind == .denied || kind == .updateRequired
    }
}
