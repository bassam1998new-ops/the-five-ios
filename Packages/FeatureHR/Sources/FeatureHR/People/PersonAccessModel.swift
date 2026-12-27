import CoreNetwork
import Foundation
import Observation

/// One person's sign-in state and what is done about it from their page.
@MainActor
@Observable
public final class PersonAccessModel {
    public let context: HRFeatureContext
    public let id: UUID
    public let signIn = LiveLoad<PersonSignIn>()
    let write = OnceWrite()
    public let change: SafeWrite<PersonAccessChange, PersonAccessChange>
    /// The change the server confirmed last.
    public private(set) var changed: PersonAccessChange?
    /// What the last invitation did. Held in memory only, and dropped when the page closes.
    public private(set) var invite: PersonInvite?

    public init(context: HRFeatureContext, id: UUID) {
        self.context = context
        self.id = id
        change = SafeWrite { change, key in
            await context.api.changePersonAccess(context.scope, key: key, id: id, change)
        }
    }

    /// Removing a login that is already linked is done on the website, so only an invitation is offered.
    public var canCancelInvitation: Bool {
        signIn.value?.canRemoveAccess == true && signIn.value?.status == .invited
    }

    public func load() async { await read() }

    func read(admission: PersonDossierAdmission? = nil) async {
        let problem = await signIn.load {
            guard let admission else { return await context.api.personSignIn(context.scope, id: id) }
            let scoped = context.api.personDossier(context.scope, employee: id) { area in
                admission.employee == self.id && admission.allows(area)
            }
            let answer = await scoped.signIn()
            guard admission.isCurrent, !Task.isCancelled else { return .failure(APIProblem(.denied)) }
            return answer
        }
        guard admission?.isCurrent != false else { return }
        // A refusal here only means the person may not manage this sign-in; the record stays.
        if let problem, problem.kind != .denied {
            context.noteEmployeeProblem(problem)
        }
    }

    public func send(_ delivery: InviteDelivery) async {
        guard signIn.value?.canInvite == true, !change.isSending else { return }
        invite = nil
        changed = nil
        invite = await write.run(
            context, reload: { await load() },
            { await context.api.invitePerson(context.scope, id: id, delivery) }
        )
    }

    public func perform(_ next: PersonAccessChange) async {
        let allowed = next == .resetSignIn ? signIn.value?.canResetSignIn == true : canCancelInvitation
        guard allowed, !write.isSending else { return }
        invite = nil
        changed = nil
        await change.send(next)
        if change.isSaved {
            await confirmed(next)
        } else if case let .refused(problem) = change.phase {
            context.noteEmployeeProblem(problem)
            await load()
        }
    }

    /// After the server's receipt, including one reached by checking again.
    public func confirmed(_ done: PersonAccessChange) async {
        changed = done
        await load()
    }

    public func forget() {
        invite = nil
        changed = nil
        write.clear()
        change.clear()
    }
}
