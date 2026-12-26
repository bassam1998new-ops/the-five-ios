import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class CandidateIntakeModel: Identifiable {
    let id = UUID()
    let write: SafeWrite<CandidateIntake, CandidateIntakeReceipt>
    private let parent: CandidatesModel
    var name = ""
    var title = ""
    var company = ""
    var experience = ""
    var city = ""
    var email = ""
    var phone = ""
    var source = ""
    var roleID: UUID?
    private(set) var receipt: CandidateIntakeReceipt?
    private(set) var validation: String?
    private(set) var abilityProblem: APIProblem?
    private(set) var checking = false
    /// A distinct-person override only follows a specific server name conflict and explicit confirmation.
    private var duplicate: CandidateIntake?
    private var distinctConfirmed = false

    init(parent: CandidatesModel) {
        self.parent = parent
        write = SafeWrite { [api = parent.api, scope = parent.scope] draft, key in
            await api.createCandidate(scope, key: key, draft)
        }
    }

    var roles: [HiringRole] {
        parent.roles.value?.roles.filter {
            $0.status == .open && parent.admission.assignableRoles.contains($0.id)
        } ?? []
    }

    private var baseDraft: CandidateIntake {
        var draft = CandidateIntake(name: HiringInput.clean(name))
        draft.title = HiringInput.clean(title).nilIfEmpty
        draft.company = HiringInput.clean(company).nilIfEmpty
        draft.experience = HiringInput.clean(experience).nilIfEmpty
        draft.city = HiringInput.clean(city).nilIfEmpty
        draft.email = HiringInput.clean(email).nilIfEmpty
        draft.phone = HiringInput.western(HiringInput.clean(phone)).nilIfEmpty
        draft.source = HiringInput.clean(source).nilIfEmpty
        draft.roleID = roleID
        return draft
    }

    var draft: CandidateIntake {
        var result = baseDraft
        result.distinct = duplicate == result && distinctConfirmed
        return result
    }

    var canConfirmDistinct: Bool {
        duplicate == baseDraft && !distinctConfirmed && !isLocked
    }

    /// The exact server field is required; email/phone conflicts have no override.
    func recordDuplicateConflict(_ problem: APIProblem, sent: CandidateIntake) {
        duplicate = problem.kind == .conflict && problem.fields["distinct"] == "confirm" && !sent.distinct
            ? sent : nil
        distinctConfirmed = false
    }

    func confirmDistinct() {
        guard canConfirmDistinct else { return }
        distinctConfirmed = true
    }

    var isLocked: Bool {
        checking || write.isSending || write.unconfirmedDraft != nil || write.isSaved
    }

    var canClose: Bool {
        !checking && !write.isSending
    }

    func submit() async {
        guard !checking, !write.isSending, !write.isSaved else { return }
        checking = true
        defer { checking = false }
        validation = nil
        abilityProblem = await parent.checkIntake()
        guard parent.mayAddCandidate else {
            if abilityProblem == nil { abilityProblem = APIProblem(.denied) }
            if abilityProblem?.removesAccess == true {
                retire()
                abilityProblem = APIProblem(.denied)
            }
            return
        }
        let sent = write.unconfirmedDraft ?? draft
        guard sent.isValid, sent.roleID == nil || roles.contains(where: { $0.id == sent.roleID }) else {
            validation = "intake.invalid"
            return
        }
        let result = await write.send(sent)
        if let problem = write.problem {
            if problem.kind == .conflict { recordDuplicateConflict(problem, sent: sent) }
            if problem.removesAccess {
                retire()
            }
            await parent.tell(problem)
            return
        }
        if write.isSaved {
            receipt = result
            await parent.reload()
        }
    }

    func retire() {
        write.retire()
        receipt = nil
        validation = nil
        abilityProblem = nil
        duplicate = nil
        distinctConfirmed = false
        name = ""
        title = ""
        company = ""
        experience = ""
        city = ""
        email = ""
        phone = ""
        source = ""
        roleID = nil
    }
}
