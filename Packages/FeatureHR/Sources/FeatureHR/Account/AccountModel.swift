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

    var id: String {
        rawValue
    }
}

struct EmergencyDraft: Equatable {
    var name = ""
    var phone = ""
}

@MainActor
@Observable
final class AccountModel {
    let profile = LiveLoad<OwnProfileState>()
    let phoneWrite: SafeWrite<ProfileChange, ProfileReceipt>
    let contactWrite: SafeWrite<ProfileChange, ProfileReceipt>
    var editor: ProfileEditor?
    var phoneDraft = ""
    var emergencyDraft = EmergencyDraft()
    /// Catalog keys for what is wrong with a field.
    private(set) var phoneError: String?
    private(set) var nameError: String?
    /// Catalog key of the last confirmed change.
    private(set) var notice: String?

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void) {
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
    }

    var linked: AccountProfile? {
        if case let .linked(value) = profile.value {
            return value
        }
        return nil
    }

    func load() async {
        let problem = await profile.load {
            switch await api.ownProfile(scope) {
            case let .success(value): .success(.linked(value))
            case let .failure(problem) where problem.kind == .notFound: .success(.unlinked)
            case let .failure(problem): .failure(problem)
            }
        }
        if let problem, problem.affectsAccount {
            report(problem)
        }
    }

    /// Opening a form never drops a change that is still waiting to be checked.
    func edit(_ next: ProfileEditor) {
        notice = nil
        phoneError = nil
        nameError = nil
        switch next {
        case .phone where phoneWrite.unconfirmedDraft == nil:
            phoneWrite.clear()
            phoneDraft = linked?.phone ?? ""
        case .emergency where contactWrite.unconfirmedDraft == nil:
            contactWrite.clear()
            emergencyDraft = EmergencyDraft(
                name: linked?.emergencyContact?.name ?? "", phone: linked?.emergencyContact?.phone ?? ""
            )
        default: break
        }
        editor = next
    }

    func savePhone() async {
        let phone = AccountInput.normalized(phoneDraft)
        phoneError = AccountInput.isPhone(phone) ? nil : "phone.invalid"
        guard phoneError == nil else { return }
        await phoneWrite.send(.phone(phone))
        if phoneWrite.isSaved {
            await saved("phone.done")
        }
    }

    func saveEmergencyContact() async {
        let name = emergencyDraft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let phone = AccountInput.normalized(emergencyDraft.phone)
        nameError = AccountInput.isName(name) ? nil : "emergency.invalidName"
        phoneError = AccountInput.isPhone(phone) ? nil : "emergency.invalidPhone"
        guard nameError == nil, phoneError == nil else { return }
        await contactWrite.send(.emergencyContact(name: name, phone: phone))
        if contactWrite.isSaved {
            await saved("emergency.done")
        }
    }

    /// After the server confirmed a change, by the first send or by a later check.
    func saved(_ noticeKey: String) async {
        editor = nil
        notice = noticeKey
        await load()
    }
}

extension APIProblem {
    /// Answers the shell must hear about, because they change what the whole app may show.
    var affectsAccount: Bool {
        kind == .signedOut || kind == .denied || kind == .updateRequired
    }
}
