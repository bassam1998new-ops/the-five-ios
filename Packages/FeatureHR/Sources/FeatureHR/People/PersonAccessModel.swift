import CoreNetwork
import Foundation
import Observation

/// One person's sign-in state and the invitation sent from their page.
@MainActor
@Observable
public final class PersonAccessModel {
    public let context: HRFeatureContext
    public let id: UUID
    public let signIn = LiveLoad<PersonSignIn>()
    let write = OnceWrite()
    /// What the last invitation did. Held in memory only, and dropped when the page closes.
    public private(set) var invite: PersonInvite?

    public init(context: HRFeatureContext, id: UUID) {
        self.context = context
        self.id = id
    }

    public func load() async {
        let problem = await signIn.load { await context.api.personSignIn(context.scope, id: id) }
        // A refusal here only means the person may not manage this sign-in; the record stays.
        if let problem, problem.kind != .denied {
            context.noteEmployeeProblem(problem)
        }
    }

    public func send(_ delivery: InviteDelivery) async {
        guard signIn.value?.canInvite == true else { return }
        invite = nil
        invite = await write.run(
            context, reload: { await load() },
            { await context.api.invitePerson(context.scope, id: id, delivery) }
        )
    }

    public func forget() {
        invite = nil
        write.clear()
    }
}
