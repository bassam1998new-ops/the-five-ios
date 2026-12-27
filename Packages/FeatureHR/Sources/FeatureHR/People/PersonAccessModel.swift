import CoreNetwork
import Foundation
import Observation

/// One person's sign-in state and what is done about it from their page.
@MainActor
@Observable
public final class PersonAccessModel: PersonDossierRetiring {
    public let context: HRFeatureContext
    public let id: UUID
    public private(set) var signIn = LiveLoad<PersonSignIn>()
    private let requiresDossier: Bool
    @ObservationIgnored private var admission: PersonDossierAdmission?
    @ObservationIgnored private var changeAdmission: PersonDossierAdmission?
    let write = OnceWrite()
    public let change: SafeWrite<PersonAccessChange, PersonAccessChange>
    /// The change the server confirmed last.
    public private(set) var changed: PersonAccessChange?
    /// What the last invitation did. Held in memory only, and dropped when the page closes.
    public private(set) var invite: PersonInvite?

    public init(context: HRFeatureContext, id: UUID, requiresDossier: Bool = false) {
        self.context = context
        self.id = id
        self.requiresDossier = requiresDossier
        change = SafeWrite { change, key in
            await context.api.changePersonAccess(context.scope, key: key, id: id, change)
        }
    }

    /// Removing a login that is already linked is done on the website, so only an invitation is offered.
    public var canCancelInvitation: Bool {
        signIn.value?.canRemoveAccess == true && signIn.value?.status == .invited
    }

    public func load() async { await read(for: admission) }

    func read(admission: PersonDossierAdmission) async {
        guard requiresDossier, admission.employee == id, admission.checkCurrent() else { return }
        self.admission = admission
        admission.follow(self)
        await read(for: admission)
    }

    /// A callback belongs to the lease that started it, not a newer selection of the same UUID.
    private func stillAdmitted(_ selected: PersonDossierAdmission?) -> Bool {
        if !requiresDossier { return true }
        guard let selected, admission === selected, selected.employee == id else { return false }
        return selected.checkCurrent()
    }

    private func read(for selected: PersonDossierAdmission?) async {
        guard stillAdmitted(selected) else { return }
        let problem = await signIn.load {
            guard let selected else { return await context.api.personSignIn(context.scope, id: id) }
            let scoped = context.api.personDossier(context.scope, employee: id) { area in
                self.admission === selected && selected.allows(area) && selected.employee == self.id
            }
            let answer = await scoped.signIn()
            guard stillAdmitted(selected), !Task.isCancelled else { return .failure(APIProblem(.denied)) }
            return answer
        }
        guard stillAdmitted(selected) else { return }
        // A refusal here only means the person may not manage this sign-in; the record stays.
        if let problem, problem.kind != .denied {
            context.noteEmployeeProblem(problem)
        }
    }

    public func send(_ delivery: InviteDelivery) async {
        guard signIn.value?.canInvite == true, !change.isSending else { return }
        let selected = admission
        invite = nil
        changed = nil
        let answer = await write.run(
            context, reload: { await read(for: selected) },
            { await context.api.invitePerson(context.scope, id: id, delivery) }
        )
        if stillAdmitted(selected) { invite = answer }
    }

    public func perform(_ next: PersonAccessChange) async {
        let allowed = next == .resetSignIn ? signIn.value?.canResetSignIn == true : canCancelInvitation
        guard allowed, !write.isSending else { return }
        if !change.isSending, change.unconfirmedDraft == nil { changeAdmission = admission }
        let selected = changeAdmission
        invite = nil
        changed = nil
        await change.send(next)
        if change.isSaved {
            await confirmed(next, for: selected)
        } else if case let .refused(problem) = change.phase, stillAdmitted(selected) {
            context.noteEmployeeProblem(problem)
            await read(for: selected)
        }
    }

    /// After the server's receipt, including one reached by checking again.
    public func confirmed(_ done: PersonAccessChange) async { await confirmed(done, for: changeAdmission) }

    private func confirmed(_ done: PersonAccessChange, for selected: PersonDossierAdmission?) async {
        guard stillAdmitted(selected) else { return }
        changed = done
        await read(for: selected)
    }

    func retireDossier() {
        signIn = LiveLoad()
        invite = nil
        changed = nil
        // Drop only private display state, not a previously sent change's exact receipt or key.
    }

    public func forget() {
        invite = nil
        changed = nil
        write.clear()
        change.clear()
    }
}
