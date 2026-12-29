import CoreNetwork
import Foundation
import Observation

/// A retry keeps the exact original selected-record lease, even when that employee is selected again.
@MainActor
private final class SelectedAccessLeases {
    var current: PersonDossierAdmission?
    var intent: PersonDossierAdmission?

    func admits(_ selected: PersonDossierAdmission?, employee: UUID) -> Bool {
        guard let selected, current === selected, selected.employee == employee else { return false }
        return selected.checkCurrent()
    }

    func access(_ context: HRFeatureContext, employee: UUID, selected: PersonDossierAdmission) -> PersonDossierAccess {
        context.api.personDossier(context.scope, employee: employee) { area in
            self.admits(selected, employee: employee) && selected.allows(area)
        }
    }
}

/// One person's sign-in state and what is done about it from their page.
@MainActor
@Observable
public final class PersonAccessModel: PersonDossierRetiring {
    public let context: HRFeatureContext
    public let id: UUID
    public private(set) var signIn = LiveLoad<PersonSignIn>()
    private let requiresDossier: Bool
    @ObservationIgnored private let leases: SelectedAccessLeases
    let write = OnceWrite()
    public let change: SafeWrite<PersonAccessChange, PersonAccessChange>
    /// The change the server confirmed last.
    public private(set) var changed: PersonAccessChange?
    /// What the last invitation did. Held in memory only, and dropped when the page closes.
    public private(set) var invite: PersonInvite?
    public private(set) var isInvitationSending = false
    /// Sign-in status cannot establish whether an earlier unkeyed send delivered an email or link.
    /// Keep this hold with the retained selected-person model, not its private display receipt.
    public private(set) var invitationUnconfirmed = false
    @ObservationIgnored private var inviteDisplay = UUID()

    public var canStartInvitation: Bool {
        context.isCurrent() && (!requiresDossier || leases.current?.isCurrent == true)
            && signIn.value?.canInvite == true && signIn.problem == nil && !signIn.isLoading
            && !isInvitationSending && !invitationUnconfirmed && !write.isLocked
            && !change.isSending && change.unconfirmedDraft == nil
    }

    public init(context: HRFeatureContext, id: UUID, requiresDossier: Bool = false) {
        self.context = context
        self.id = id
        self.requiresDossier = requiresDossier
        let leases = SelectedAccessLeases()
        self.leases = leases
        change = SafeWrite { change, key in
            guard requiresDossier else {
                return await context.api.changePersonAccess(context.scope, key: key, id: id, change)
            }
            guard let selected = leases.intent, leases.admits(selected, employee: id) else {
                return .failure(APIProblem(.signedOut))
            }
            let answer = await leases.access(context, employee: id, selected: selected).changeSignIn(change, key: key)
            _ = selected.checkCurrent()
            return answer
        }
    }

    /// Removing a login that is already linked is done on the website, so only an invitation is offered.
    public var canCancelInvitation: Bool {
        signIn.value?.canRemoveAccess == true && signIn.value?.status == .invited
    }

    public func load() async { await read(for: leases.current) }

    func read(admission: PersonDossierAdmission) async {
        guard requiresDossier, admission.employee == id, admission.checkCurrent() else { return }
        leases.current = admission
        admission.follow(self)
        await read(for: admission)
    }

    /// A callback belongs to the lease that started it, not a newer selection of the same UUID.
    private func stillAdmitted(_ selected: PersonDossierAdmission?) -> Bool {
        guard context.isCurrent() else { return false }
        if !requiresDossier { return true }
        return leases.admits(selected, employee: id)
    }

    private func access(for selected: PersonDossierAdmission?) -> PersonDossierAccess {
        context.api.personDossier(context.scope, employee: id) { area in
            self.stillAdmitted(selected) && (!self.requiresDossier || selected?.allows(area) == true)
        }
    }

    private func read(for selected: PersonDossierAdmission?) async {
        guard stillAdmitted(selected) else { return }
        let problem = await signIn.load {
            let answer = await access(for: selected).signIn()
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
        let selected = leases.current
        guard stillAdmitted(selected), canStartInvitation else { return }
        let display = inviteDisplay
        isInvitationSending = true
        defer { isInvitationSending = false }
        invite = nil
        changed = nil
        let answer = await write.run(
            context, reload: { await read(for: selected) }, reports: { stillAdmitted(selected) },
            { await access(for: selected).invite(delivery) }
        )
        if write.phase == .unconfirmed || answer == .emailUnknown {
            invitationUnconfirmed = true
        } else if declinedInviteNeedsFreshStatus {
            await read(for: selected)
        }
        guard stillAdmitted(selected), display == inviteDisplay, !Task.isCancelled else { return }
        invite = answer
    }

    private var declinedInviteNeedsFreshStatus: Bool {
        guard case let .refused(problem) = write.phase else { return false }
        return [.signedOut, .denied, .notAvailable].contains(problem.kind)
    }

    /// Refresh only the current person's sign-in status. Even an invited status is not evidence
    /// of the earlier unkeyed operation, so a successful read never removes the hold.
    public func checkInvitationStatus() async {
        guard invitationUnconfirmed, !isInvitationSending, !signIn.isLoading else { return }
        await read(for: leases.current)
    }

    public func perform(_ next: PersonAccessChange) async {
        let current = leases.current
        let allowed = next == .resetSignIn ? signIn.value?.canResetSignIn == true : canCancelInvitation
        guard stillAdmitted(current), allowed, !isInvitationSending,
              !signIn.isLoading, signIn.problem == nil else { return }
        if !change.isSending, change.unconfirmedDraft == nil { leases.intent = current }
        let selected = leases.intent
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
    public func confirmed(_ done: PersonAccessChange) async { await confirmed(done, for: leases.intent) }

    private func confirmed(_ done: PersonAccessChange, for selected: PersonDossierAdmission?) async {
        guard stillAdmitted(selected) else { return }
        changed = done
        await read(for: selected)
    }

    func retireDossier() {
        inviteDisplay = UUID()
        signIn = LiveLoad()
        invite = nil
        changed = nil
        // Drop only private display state, not a previously sent change's exact receipt or key.
    }

    public func forget() {
        inviteDisplay = UUID()
        invite = nil
        changed = nil
        if !isInvitationSending, !invitationUnconfirmed { write.clear() }
        change.clear()
    }
}
